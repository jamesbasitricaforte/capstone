import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/voice_call.dart';

class VoiceCallException implements Exception {
  const VoiceCallException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Signaling and media handling for one-to-one voice calls.
///
/// The caller writes an SDP offer on the `calls/{callId}` document, the
/// receiver answers on the same document, and both sides exchange ICE
/// candidates through the `callerCandidates` / `receiverCandidates`
/// sub-collections. Firestore security rules allow only the two participants
/// to read and write those documents.
class VoiceCallService {
  VoiceCallService({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  static const MethodChannel _microphoneChannel = MethodChannel(
    'project_rescue/microphone',
  );

  /// Public STUN servers used to discover the best network path. A TURN
  /// server can be supplied at build time for networks (mobile data, strict
  /// carrier NAT) where a direct peer-to-peer path cannot be found:
  ///
  /// ```
  /// flutter build apk \
  ///   --dart-define=VOICE_TURN_URL=turn:turn.example.com:3478 \
  ///   --dart-define=VOICE_TURN_USERNAME=user \
  ///   --dart-define=VOICE_TURN_CREDENTIAL=secret
  /// ```
  static const List<String> _defaultStunUrls = <String>[
    'stun:stun.l.google.com:19302',
    'stun:stun1.l.google.com:19302',
    'stun:stun.cloudflare.com:3478',
  ];
  static const String _turnUrl = String.fromEnvironment('VOICE_TURN_URL');
  static const String _turnUsername = String.fromEnvironment(
    'VOICE_TURN_USERNAME',
  );
  static const String _turnCredential = String.fromEnvironment(
    'VOICE_TURN_CREDENTIAL',
  );

  @visibleForTesting
  static Map<String, dynamic> buildIceConfiguration({
    List<String> stunUrls = _defaultStunUrls,
    String turnUrl = _turnUrl,
    String turnUsername = _turnUsername,
    String turnCredential = _turnCredential,
  }) {
    final servers = <Map<String, dynamic>>[
      for (final url in stunUrls) <String, dynamic>{'urls': url},
    ];
    final trimmedTurnUrl = turnUrl.trim();
    if (trimmedTurnUrl.isNotEmpty) {
      servers.add(<String, dynamic>{
        'urls': trimmedTurnUrl,
        if (turnUsername.isNotEmpty) 'username': turnUsername,
        if (turnCredential.isNotEmpty) 'credential': turnCredential,
      });
    }
    return <String, dynamic>{'iceServers': servers};
  }

  static final Map<String, dynamic> _iceServers = buildIceConfiguration();

  static const Duration _ringTimeout = Duration(seconds: 45);
  static const Duration _connectTimeout = Duration(seconds: 45);

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _candidateSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _callSubscription;
  Timer? _ringTimer;
  Timer? _connectTimer;
  Future<void>? _cleanupFuture;
  Future<void>? _remoteAnswerFuture;
  String? _activeCallId;
  bool _remoteDescriptionApplied = false;
  bool _speakerOn = true;
  bool _muted = false;
  bool _videoEnabled = true;
  bool _isFrontCamera = true;
  String _activeCallType = 'voice';
  RTCVideoRenderer? _remoteRenderer;
  bool _remoteRendererReady = false;
  final Set<String> _appliedCandidates = <String>{};

  CollectionReference<Map<String, dynamic>> get _calls =>
      _firestore.collection('calls');

  String? get currentUserId => _auth.currentUser?.uid;
  bool get hasActiveCall => _activeCallId != null;

  /// Remote media stream, available once the peer connection receives a track.
  MediaStream? get remoteStream => _remoteStream;

  /// Local media stream (audio, and video for video calls).
  MediaStream? get localStream => _localStream;

  bool get isVideoEnabled => _videoEnabled;
  bool get isFrontCamera => _isFrontCamera;
  String get activeCallType => _activeCallType;

  Stream<VoiceCall> watchIncomingCalls() {
    final uid = currentUserId;
    if (uid == null) {
      return const Stream<VoiceCall>.empty();
    }
    return _calls.where('receiverId', isEqualTo: uid).snapshots().asyncExpand((
      snapshot,
    ) async* {
      for (final document in snapshot.docs) {
        final data = document.data();
        if (data['status'] != 'ringing') continue;
        final offer = data['offer'];
        if (offer is! Map ||
            offer['type'] != 'offer' ||
            offer['sdp'] is! String ||
            (offer['sdp'] as String).isEmpty) {
          continue;
        }
        final call = VoiceCall.fromDocument(document);
        final age = DateTime.now().difference(call.createdAt);
        if (age <= const Duration(seconds: 45)) yield call;
      }
    });
  }

  Stream<VoiceCall> watchCall(String callId) {
    return _calls.doc(callId).snapshots().map(VoiceCall.fromDocument);
  }

  Stream<List<VoiceCall>> watchCallHistory() => _watchCalls();

  /// Calls belonging to one chat thread, so they can be shown inline with the
  /// conversation messages instead of a separate call history list.
  Stream<List<VoiceCall>> watchConversationCalls(String conversationId) =>
      _watchCalls(conversationId: conversationId);

  Stream<List<VoiceCall>> _watchCalls({String? conversationId}) {
    final uid = currentUserId;
    if (uid == null) return const Stream<List<VoiceCall>>.empty();

    late StreamController<List<VoiceCall>> controller;
    final callsById = <String, VoiceCall>{};
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? callerSubscription;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
    receiverSubscription;

    void ingest(QuerySnapshot<Map<String, dynamic>> snapshot) {
      for (final document in snapshot.docs) {
        final call = VoiceCall.fromDocument(document);
        if (conversationId != null && call.conversationId != conversationId) {
          continue;
        }
        callsById[document.id] = call;
      }
      final calls = callsById.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (!controller.isClosed) controller.add(List.unmodifiable(calls));
    }

    controller = StreamController<List<VoiceCall>>(
      onListen: () {
        callerSubscription = _calls
            .where('callerId', isEqualTo: uid)
            .snapshots()
            .listen(ingest);
        receiverSubscription = _calls
            .where('receiverId', isEqualTo: uid)
            .snapshots()
            .listen(ingest);
      },
      onCancel: () async {
        await callerSubscription?.cancel();
        await receiverSubscription?.cancel();
      },
    );
    return controller.stream;
  }

  Future<void> requestMicrophonePermission() async {
    if (kIsWeb) return;
    String status;
    try {
      status =
          await _microphoneChannel.invokeMethod<String>(
            'requestMicrophonePermission',
          ) ??
          'denied';
    } on MissingPluginException {
      // Desktop and other unsupported platforms fall back to the permission
      // prompt raised by getUserMedia itself.
      return;
    } on PlatformException catch (error) {
      throw VoiceCallException(
        'Could not request microphone permission: ${error.message ?? error.code}',
      );
    } catch (_) {
      throw const VoiceCallException(
        'Microphone permission could not be requested.',
      );
    }
    if (status == 'permanentlyDenied') {
      throw const VoiceCallException(
        'Microphone permission is blocked. Enable it in Android app settings.',
      );
    }
    if (status != 'granted') {
      throw const VoiceCallException(
        'Microphone permission denied. Allow microphone access and try again.',
      );
    }
  }

  Future<void> requestCameraPermission() async {
    if (kIsWeb) return;
    // Best-effort: the native channel may not implement camera requests yet.
    // getUserMedia will also trigger the system prompt when needed.
    try {
      final status = await _microphoneChannel.invokeMethod<String>(
        'requestCameraPermission',
      );
      if (status == 'permanentlyDenied') {
        throw const VoiceCallException(
          'Camera permission is blocked. Enable it in Android app settings.',
        );
      }
      if (status == 'denied') {
        throw const VoiceCallException(
          'Camera permission denied. Allow camera access and try again.',
        );
      }
    } on MissingPluginException {
      return;
    } on VoiceCallException {
      rethrow;
    } catch (_) {
      return;
    }
  }

  Future<VoiceCall> startCall({
    required String conversationId,
    required String receiverId,
    required String receiverName,
    String? receiverPhoto,
    String callType = 'voice',
  }) async {
    final caller = _auth.currentUser;
    if (caller == null) {
      throw const VoiceCallException('Please sign in to make a call.');
    }
    if (caller.uid == receiverId) {
      throw const VoiceCallException('You cannot call yourself.');
    }

    if (_activeCallId != null) {
      throw const VoiceCallException('You are already in another call.');
    }
    final isVideo = callType == 'video';
    // Release anything left over from a previous call before starting a new
    // one, then ask for permissions before writing to Firestore.
    await cleanup();
    await requestMicrophonePermission();
    if (isVideo) {
      await requestCameraPermission();
    }

    final callerDocument = await _firestore
        .collection('users')
        .doc(caller.uid)
        .get();
    final callerData = callerDocument.data();
    final callerName =
        callerData?['full_name'] as String? ??
        callerData?['company_name'] as String? ??
        caller.displayName ??
        caller.email ??
        'Unknown caller';
    final callerPhoto =
        callerData?['profile_photo_url'] as String? ?? caller.photoURL;

    final callReference = _calls.doc();
    final callId = callReference.id;
    _activeCallId = callId;
    _activeCallType = callType;
    _videoEnabled = isVideo;
    _isFrontCamera = true;

    await callReference.set({
      'callId': callId,
      'conversationId': conversationId,
      'callerId': caller.uid,
      'callerName': callerName,
      'callerPhoto': callerPhoto,
      'receiverId': receiverId,
      'receiverName': receiverName,
      'receiverPhoto': receiverPhoto,
      'callType': callType,
      'status': 'calling',
      'offer': null,
      'answer': null,
      'createdAt': FieldValue.serverTimestamp(),
      'acceptedAt': null,
      'connectedAt': null,
      'endedAt': null,
      'endedBy': null,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    try {
      await _initializePeerConnection(callId, isCaller: true);
      await _startLocalMedia(video: isVideo);

      final offer = await _peerConnection!.createOffer(
        isVideo
            ? <String, dynamic>{
                'offerToReceiveAudio': true,
                'offerToReceiveVideo': true,
              }
            : <String, dynamic>{},
      );
      _logAudioDirections('local offer', offer.sdp);
      await _peerConnection!.setLocalDescription(offer);
      await callReference.update({
        'status': 'ringing',
        'offer': offer.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      _startRingTimer(callId);
      await listenToCallForCaller(callId);
      final snapshot = await callReference.get();
      return VoiceCall.fromDocument(snapshot);
    } catch (_) {
      try {
        await callReference.update({
          'status': 'failed',
          'endedAt': FieldValue.serverTimestamp(),
          'endedBy': caller.uid,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {
        // Keep the original setup error; cleanup still releases the mic/camera.
      } finally {
        await cleanup();
      }
      rethrow;
    }
  }

  Future<void> acceptCall(VoiceCall call) async {
    final uid = currentUserId;
    if (uid == null) throw const VoiceCallException('Please sign in first.');
    if (uid != call.receiverId) {
      throw const VoiceCallException('Only the intended receiver can accept.');
    }
    if (_activeCallId != null && _activeCallId != call.id) {
      throw const VoiceCallException('You are already in another call.');
    }
    final isVideo = call.isVideo;
    await cleanup();
    await requestMicrophonePermission();
    if (isVideo) {
      await requestCameraPermission();
    }
    final callReference = _calls.doc(call.id);
    final offerData = await _firestore.runTransaction<Map<String, dynamic>>((
      transaction,
    ) async {
      final snapshot = await transaction.get(callReference);
      final data = snapshot.data();
      if (data == null ||
          data['receiverId'] != uid ||
          data['status'] != 'ringing') {
        throw const VoiceCallException('This call is no longer available.');
      }
      final offer = data['offer'];
      if (offer is! Map ||
          offer['type'] != 'offer' ||
          offer['sdp'] is! String ||
          (offer['sdp'] as String).isEmpty) {
        throw const VoiceCallException(
          'The caller is still preparing the connection. Please try again.',
        );
      }
      transaction.update(callReference, {
        'status': 'accepted',
        'acceptedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return Map<String, dynamic>.from(offer);
    });

    _activeCallId = call.id;
    _activeCallType = call.callType;
    _videoEnabled = isVideo;
    _isFrontCamera = true;
    try {
      await _initializePeerConnection(call.id, isCaller: false);
      // Add local media before applying the offer. In Unified Plan a track
      // added after the offer would land on a new m-line that an answer cannot
      // negotiate, leaving the receiver silent.
      await _startLocalMedia(video: isVideo);
      await _peerConnection!.setRemoteDescription(
        RTCSessionDescription(
          offerData['sdp'] as String?,
          offerData['type'] as String?,
        ),
      );
      _logAudioDirections('remote offer', offerData['sdp'] as String?);
      _remoteDescriptionApplied = true;
      await _listenForRemoteCandidates(
        call.id,
        collectionName: 'callerCandidates',
      );

      final answer = await _peerConnection!.createAnswer(
        isVideo
            ? <String, dynamic>{
                'offerToReceiveAudio': true,
                'offerToReceiveVideo': true,
              }
            : <String, dynamic>{},
      );
      _logAudioDirections('local answer', answer.sdp);
      await _peerConnection!.setLocalDescription(answer);
      await callReference.update({
        'status': 'connecting',
        'answer': answer.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _startConnectTimer(call.id);
      unawaited(_listenToCall(call.id, isCaller: false));
    } catch (_) {
      try {
        await failCall(call.id);
      } finally {
        await cleanup();
      }
      rethrow;
    }
  }

  Future<void> _initializePeerConnection(
    String callId, {
    required bool isCaller,
  }) async {
    final previous = _peerConnection;
    _peerConnection = null;
    if (previous != null) {
      try {
        await previous.close();
      } catch (_) {}
      try {
        await previous.dispose();
      } catch (_) {}
    }

    _remoteDescriptionApplied = false;
    _appliedCandidates.clear();

    // Put Android into voice-call routing before the session starts so remote
    // audio is not played through a silent media route.
    await _configureAndroidAudio();
    // On web, remote audio is only played once the stream is attached to a
    // renderer (which creates a hidden <audio> element). Native platforms use
    // the built-in audio device module instead.
    await _ensureRemoteRenderer();

    final peerConnection = await createPeerConnection(_iceServers);
    _peerConnection = peerConnection;

    peerConnection.onIceCandidate = (candidate) {
      final value = candidate.candidate;
      if (value == null || value.isEmpty) return;
      unawaited(
        _addCandidate(
          callId,
          isCaller ? 'callerCandidates' : 'receiverCandidates',
          candidate,
        ),
      );
    };

    peerConnection.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _attachRemoteStream(event.streams.first);
      }
    };
    // `onAddStream` is still emitted by older WebRTC builds.
    peerConnection.onAddStream = (stream) {
      _attachRemoteStream(stream);
    };

    peerConnection.onConnectionState = (state) {
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _cancelConnectTimer();
          // Re-apply the route after the call is live: some Android devices
          // reset the audio route a few seconds into the session.
          unawaited(_applyAudioRouting());
          unawaited(_markConnected(callId));
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          unawaited(failCall(callId));
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
        case RTCPeerConnectionState.RTCPeerConnectionStateNew:
        case RTCPeerConnectionState.RTCPeerConnectionStateConnecting:
          break;
      }
    };
  }

  Future<void> _configureAndroidAudio() async {
    if (kIsWeb) return;
    try {
      await Helper.setAndroidAudioConfiguration(
        AndroidAudioConfiguration.communication,
      );
    } catch (error) {
      debugPrint('Could not configure Android call audio: $error');
    }
  }

  Future<void> _ensureRemoteRenderer() async {
    if (!kIsWeb) return;
    final renderer = _remoteRenderer ??= RTCVideoRenderer();
    if (_remoteRendererReady) return;
    try {
      await renderer.initialize();
      _remoteRendererReady = true;
    } catch (error) {
      debugPrint('Could not initialize the remote audio renderer: $error');
    }
  }

  void _attachRemoteStream(MediaStream stream) {
    _remoteStream = stream;
    debugPrint(
      'Call remote stream: audio=${stream.getAudioTracks().length} '
      'video=${stream.getVideoTracks().length}',
    );
    final renderer = _remoteRenderer;
    if (renderer == null) return;
    // For video calls the visible UI renderer plays the stream; avoid attaching
    // the same web stream to the hidden audio renderer to prevent double audio.
    if (_activeCallType == 'video' && kIsWeb) return;
    renderer.srcObject = stream;
    // The web renderer creates a hidden <audio> element. Force it unmuted so
    // the far end is always audible even if the plugin marks it as local.
    if (kIsWeb) {
      try {
        renderer.muted = false;
      } catch (_) {}
      unawaited(_applyWebVolume());
    }
  }

  Future<void> _startLocalMedia({required bool video}) async {
    final peerConnection = _peerConnection;
    if (peerConnection == null) {
      throw const VoiceCallException('The call connection is not ready.');
    }

    var stream = _localStream;
    final needsVideo = video;
    final hasAudio = stream != null && stream.getAudioTracks().isNotEmpty;
    final hasVideo = stream != null && stream.getVideoTracks().isNotEmpty;
    if (stream == null || !hasAudio || (needsVideo && !hasVideo)) {
      final constraints = <String, dynamic>{
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': needsVideo
            ? {
                'facingMode': _isFrontCamera ? 'user' : 'environment',
                'width': {'ideal': 1280},
                'height': {'ideal': 720},
              }
            : false,
      };
      stream = await navigator.mediaDevices.getUserMedia(constraints);
      _localStream = stream;
    }

    // Make sure the current peer connection really has our media. This guards
    // against a stale stream from a previous call being reused without any
    // sender attached, which produces one-way audio/video.
    final senders = await peerConnection.getSenders();
    for (final track in stream.getTracks()) {
      if (track.kind == 'audio') {
        track.enabled = !_muted;
      } else if (track.kind == 'video') {
        track.enabled = _videoEnabled;
      }
      final alreadySending = senders.any(
        (sender) => sender.track?.id == track.id,
      );
      if (!alreadySending) {
        await peerConnection.addTrack(track, stream);
      }
    }
    if (!kIsWeb) {
      try {
        await Helper.setMicrophoneMuted(_muted);
      } catch (error) {
        debugPrint('Could not reset the microphone mute state: $error');
      }
    }
    debugPrint(
      'Call local media: audio=${stream.getAudioTracks().length} '
      'video=${stream.getVideoTracks().length}',
    );
    await _applyAudioRouting();
  }

  /// Logs the audio media directions so one-way audio is easy to diagnose.
  void _logAudioDirections(String label, String? sdp) {
    if (!kDebugMode || sdp == null || sdp.isEmpty) return;
    int count(String pattern) =>
        RegExp(pattern, multiLine: true).allMatches(sdp).length;
    debugPrint(
      'Voice call $label: audioLines=${count(r'^m=audio')} '
      'sendrecv=${count(r'^a=sendrecv')} '
      'sendonly=${count(r'^a=sendonly')} '
      'recvonly=${count(r'^a=recvonly')} '
      'inactive=${count(r'^a=inactive')}',
    );
  }

  Future<void> _applyAudioRouting() async {
    if (kIsWeb) {
      await _applyWebVolume();
      return;
    }
    try {
      await Helper.setSpeakerphoneOn(_speakerOn);
    } catch (_) {
      // Some devices reject the audio-route change before the audio session
      // is fully started. The media connection is still usable.
    }
  }

  /// Browsers play the call through the device's current media output, so the
  /// speaker toggle is emulated with the remote audio volume. This keeps the
  /// control available (and useful) on web, matching the native call screen.
  Future<void> _applyWebVolume() async {
    if (!kIsWeb) return;
    final renderer = _remoteRenderer;
    if (renderer == null) return;
    try {
      await renderer.setVolume(_speakerOn ? 1.0 : 0.55);
    } catch (error) {
      debugPrint('Could not change the web call volume: $error');
    }
  }

  Future<void> _addCandidate(
    String callId,
    String collectionName,
    RTCIceCandidate candidate,
  ) async {
    try {
      await _calls.doc(callId).collection(collectionName).add({
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      debugPrint('Could not publish ICE candidate: $error');
    }
  }

  Future<void> _listenForRemoteCandidates(
    String callId, {
    required String collectionName,
  }) async {
    await _candidateSubscription?.cancel();
    _candidateSubscription = _calls
        .doc(callId)
        .collection(collectionName)
        .snapshots()
        .listen(
          (snapshot) {
            for (final document in snapshot.docs) {
              _applyRemoteCandidate(document.data());
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('Could not watch remote ICE candidates: $error');
          },
        );
  }

  void _applyRemoteCandidate(Map<String, dynamic>? data) {
    if (data == null) return;
    final candidate = data['candidate'];
    if (candidate is! String || candidate.isEmpty) return;
    final sdpMid = data['sdpMid'] as String?;
    final sdpMLineIndex = data['sdpMLineIndex'] is int
        ? data['sdpMLineIndex'] as int
        : null;
    final key = '$candidate|$sdpMid|$sdpMLineIndex';
    if (!_appliedCandidates.add(key)) return;
    final peerConnection = _peerConnection;
    if (peerConnection == null) return;
    unawaited(
      peerConnection
          .addCandidate(RTCIceCandidate(candidate, sdpMid, sdpMLineIndex))
          .catchError((Object error) {
            debugPrint('Could not apply remote ICE candidate: $error');
          }),
    );
  }

  Future<void> listenToCallForCaller(String callId) =>
      _listenToCall(callId, isCaller: true);

  Future<void> _listenToCall(String callId, {required bool isCaller}) async {
    await _callSubscription?.cancel();
    _callSubscription = _calls
        .doc(callId)
        .snapshots()
        .listen(
          (snapshot) async {
            final data = snapshot.data();
            if (data == null) return;
            final status = data['status'] as String?;
            if (status == 'accepted' ||
                status == 'connecting' ||
                status == 'connected') {
              _cancelRingTimer();
            }
            if (status == 'accepted' || status == 'connecting') {
              _startConnectTimer(callId);
            }
            if (status == 'connected') {
              _cancelConnectTimer();
            }
            if (isCaller &&
                (status == 'accepted' ||
                    status == 'connecting' ||
                    status == 'connected')) {
              final answerData = data['answer'];
              if (answerData is Map) {
                await _applyRemoteAnswer(
                  callId,
                  Map<String, dynamic>.from(answerData),
                );
              }
            }
            if (const [
              'declined',
              'cancelled',
              'ended',
              'failed',
              'missed',
            ].contains(status)) {
              // Do not await here: cleanup cancels this very subscription, and
              // awaiting its cancellation from inside the listener can deadlock.
              unawaited(cleanup());
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('Could not watch call status: $error');
          },
        );
  }

  Future<void> _applyRemoteAnswer(String callId, Map<String, dynamic> answer) {
    if (_remoteDescriptionApplied) return Future<void>.value();
    final pending = _remoteAnswerFuture;
    if (pending != null) return pending;

    late Future<void> applying;
    applying = _doApplyRemoteAnswer(callId, answer).whenComplete(() {
      if (identical(_remoteAnswerFuture, applying)) {
        _remoteAnswerFuture = null;
      }
    });
    _remoteAnswerFuture = applying;
    return applying;
  }

  Future<void> _doApplyRemoteAnswer(
    String callId,
    Map<String, dynamic> answer,
  ) async {
    final sdp = answer['sdp'];
    final type = answer['type'];
    final peerConnection = _peerConnection;
    if (peerConnection == null ||
        sdp is! String ||
        sdp.isEmpty ||
        type is! String) {
      return;
    }
    try {
      await peerConnection.setRemoteDescription(
        RTCSessionDescription(sdp, type),
      );
      _logAudioDirections('remote answer', sdp);
      _remoteDescriptionApplied = true;
      await _listenForRemoteCandidates(
        callId,
        collectionName: 'receiverCandidates',
      );
    } catch (error) {
      debugPrint('Could not apply the call answer: $error');
    }
  }

  Future<void> _markConnected(String callId) async {
    final reference = _calls.doc(callId);
    try {
      await _firestore.runTransaction<void>((transaction) async {
        final snapshot = await transaction.get(reference);
        final data = snapshot.data();
        if (data == null ||
            !const ['accepted', 'connecting'].contains(data['status'])) {
          return;
        }
        transaction.update(reference, {
          'status': 'connected',
          'connectedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (error) {
      debugPrint('Could not mark the call as connected: $error');
    }
  }

  Future<void> declineCall(VoiceCall call) =>
      _updateTerminalStatus(call.id, 'declined');

  Future<void> cancelCall(VoiceCall call) =>
      _updateTerminalStatus(call.id, 'cancelled');

  Future<void> endCall(VoiceCall call) =>
      _updateTerminalStatus(call.id, 'ended');

  Future<void> failCall(String callId) =>
      _updateTerminalStatus(callId, 'failed');

  Future<void> missCall(String callId) =>
      _updateTerminalStatus(callId, 'missed');

  Future<void> _updateTerminalStatus(String callId, String status) async {
    final uid = currentUserId;
    if (uid == null) return;
    final reference = _calls.doc(callId);
    try {
      await _firestore.runTransaction<void>((transaction) async {
        final snapshot = await transaction.get(reference);
        if (!snapshot.exists) return;
        final data = snapshot.data();
        if (data == null) return;
        if (data['callerId'] != uid && data['receiverId'] != uid) return;

        final previousStatus = data['status'] as String?;
        if (status == 'missed' &&
            !const ['calling', 'ringing'].contains(previousStatus)) {
          return;
        }
        if (const [
          'declined',
          'cancelled',
          'ended',
          'missed',
          'failed',
        ].contains(previousStatus)) {
          return;
        }

        final connectedAt = data['connectedAt'];
        final durationSeconds = connectedAt is Timestamp
            ? DateTime.now()
                  .difference(connectedAt.toDate())
                  .inSeconds
                  .clamp(0, 24 * 60 * 60)
            : 0;
        transaction.update(reference, {
          'status': status,
          'endedAt': FieldValue.serverTimestamp(),
          'endedBy': uid,
          'durationSeconds': durationSeconds,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (error) {
      debugPrint('Could not update the call status: $error');
    } finally {
      await cleanup();
    }
  }

  void _startRingTimer(String callId) {
    _cancelRingTimer();
    _ringTimer = Timer(_ringTimeout, () {
      unawaited(missCall(callId));
    });
  }

  void _cancelRingTimer() {
    _ringTimer?.cancel();
    _ringTimer = null;
  }

  void _startConnectTimer(String callId) {
    _connectTimer?.cancel();
    _connectTimer = Timer(_connectTimeout, () {
      unawaited(failCall(callId));
    });
  }

  void _cancelConnectTimer() {
    _connectTimer?.cancel();
    _connectTimer = null;
  }

  Future<void> cleanup({bool notifyCall = true}) {
    final pending = _cleanupFuture;
    if (pending != null) return pending;
    late Future<void> future;
    future = _performCleanup().whenComplete(() {
      if (identical(_cleanupFuture, future)) {
        _cleanupFuture = null;
      }
    });
    _cleanupFuture = future;
    return future;
  }

  Future<void> _performCleanup() async {
    _cancelRingTimer();
    _cancelConnectTimer();
    await _candidateSubscription?.cancel();
    _candidateSubscription = null;
    await _callSubscription?.cancel();
    _callSubscription = null;

    // Clear any microphone mute left behind by a previous call before the
    // tracks are stopped, otherwise the next call can start silent.
    if (!kIsWeb) {
      try {
        await Helper.setMicrophoneMuted(false);
      } catch (_) {}
    }

    final localStream = _localStream;
    _localStream = null;
    if (localStream != null) {
      for (final track in localStream.getTracks()) {
        try {
          await track.stop();
        } catch (_) {}
      }
      try {
        await localStream.dispose();
      } catch (_) {}
    }
    _remoteStream = null;
    final renderer = _remoteRenderer;
    if (renderer != null) {
      renderer.srcObject = null;
    }

    final peerConnection = _peerConnection;
    _peerConnection = null;
    if (peerConnection != null) {
      try {
        await peerConnection.close();
      } catch (_) {}
      try {
        await peerConnection.dispose();
      } catch (_) {}
    }

    _remoteDescriptionApplied = false;
    _remoteAnswerFuture = null;
    _appliedCandidates.clear();
    _activeCallId = null;
    _muted = false;
    _videoEnabled = true;
    _isFrontCamera = true;
    _activeCallType = 'voice';
  }

  Future<void> setMuted(bool muted) async {
    _muted = muted;
    if (!kIsWeb) {
      try {
        await Helper.setMicrophoneMuted(muted);
      } catch (_) {}
    }
    final tracks = _localStream?.getAudioTracks();
    if (tracks == null || tracks.isEmpty) return;
    for (final track in tracks) {
      track.enabled = !muted;
      if (!kIsWeb) {
        try {
          await Helper.setMicrophoneMute(muted, track);
        } catch (_) {}
      }
    }
  }

  Future<void> setSpeakerphone(bool enabled) async {
    _speakerOn = enabled;
    if (kIsWeb) {
      await _applyWebVolume();
      return;
    }
    try {
      await Helper.setSpeakerphoneOn(enabled);
    } on PlatformException catch (error) {
      throw VoiceCallException(
        'Could not change the audio output: ${error.message ?? error.code}',
      );
    }
  }

  bool get isMuted => _muted;

  Future<void> setVideoEnabled(bool enabled) async {
    _videoEnabled = enabled;
    final tracks = _localStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    for (final track in tracks) {
      track.enabled = enabled;
    }
  }

  Future<void> switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (tracks.isEmpty) {
      throw const VoiceCallException('No camera is available for this call.');
    }
    final track = tracks.first;
    try {
      await Helper.switchCamera(track);
      _isFrontCamera = !_isFrontCamera;
    } catch (error) {
      throw VoiceCallException('Could not switch camera: $error');
    }
  }

  void dispose() {
    final renderer = _remoteRenderer;
    _remoteRenderer = null;
    _remoteRendererReady = false;
    unawaited(
      cleanup().whenComplete(() async {
        if (renderer == null) return;
        renderer.srcObject = null;
        try {
          await renderer.dispose();
        } catch (_) {}
      }),
    );
  }
}
