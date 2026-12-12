import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../data/voice_call_service.dart';
import '../models/voice_call.dart';
import '../theme/app_theme.dart';
import 'profile_photo_avatar.dart';

enum _CallScreenMode { outgoing, incoming, connecting, active }

class VoiceCallScreen extends StatefulWidget {
  const VoiceCallScreen({
    super.key,
    required this.service,
    required this.call,
    required this.currentUserId,
  });

  final VoiceCallService service;
  final VoiceCall call;
  final String currentUserId;

  static Future<void> showOutgoing({
    required BuildContext context,
    required VoiceCallService service,
    required VoiceCall call,
    required String currentUserId,
  }) {
    return _show(
      context: context,
      service: service,
      call: call,
      currentUserId: currentUserId,
    );
  }

  static Future<void> showIncoming({
    required BuildContext context,
    required VoiceCallService service,
    required VoiceCall call,
    required String currentUserId,
  }) {
    return _show(
      context: context,
      service: service,
      call: call,
      currentUserId: currentUserId,
    );
  }

  static Future<void> _show({
    required BuildContext context,
    required VoiceCallService service,
    required VoiceCall call,
    required String currentUserId,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => VoiceCallScreen(
          service: service,
          call: call,
          currentUserId: currentUserId,
        ),
      ),
    );
  }

  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen> {
  static const Duration _incomingRingTimeout = Duration(seconds: 50);

  late VoiceCall _call;
  late _CallScreenMode _mode;
  StreamSubscription<VoiceCall>? _callSubscription;
  Timer? _ringTimer;
  Timer? _incomingTimeout;
  Timer? _durationTimer;
  Timer? _mediaAttachTimer;
  DateTime? _startedAt;
  Duration _duration = Duration.zero;
  bool _muted = false;
  bool _speakerOn = true;
  bool _videoEnabled = true;
  bool _actionInProgress = false;
  bool _closing = false;

  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  bool _localRendererReady = false;
  bool _remoteRendererReady = false;
  bool _remoteAttached = false;
  bool _localAttached = false;

  bool get _isVideo => _call.isVideo;

  bool get _isTerminal => const [
    VoiceCallStatus.declined,
    VoiceCallStatus.cancelled,
    VoiceCallStatus.ended,
    VoiceCallStatus.missed,
    VoiceCallStatus.failed,
  ].contains(_call.status);

  @override
  void initState() {
    super.initState();
    _call = widget.call;
    _mode = widget.currentUserId == _call.receiverId
        ? _CallScreenMode.incoming
        : _CallScreenMode.outgoing;
    _videoEnabled = _isVideo;
    if (_isTerminal) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _dismiss());
      return;
    }
    unawaited(_initRenderers());
    _watchCall();
    _mediaAttachTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      _attachMediaStreams();
    });
    if (_mode == _CallScreenMode.incoming) {
      if (!kIsWeb) {
        _playIncomingRingtone();
      }
      _incomingTimeout = Timer(_incomingRingTimeout, () {
        if (!mounted || _closing || _mode != _CallScreenMode.incoming) return;
        unawaited(_hangUp());
      });
    }
  }

  Future<void> _initRenderers() async {
    try {
      await _localRenderer.initialize();
      _localRendererReady = true;
    } catch (e) {
      debugPrint('Could not init local video renderer: $e');
    }
    try {
      await _remoteRenderer.initialize();
      _remoteRendererReady = true;
    } catch (e) {
      debugPrint('Could not init remote video renderer: $e');
    }
    _attachMediaStreams();
  }

  void _attachMediaStreams() {
    if (!mounted) return;
    final local = widget.service.localStream;
    final remote = widget.service.remoteStream;
    var changed = false;

    if (_localRendererReady && local != null && !_localAttached) {
      _localRenderer.srcObject = local;
      _localAttached = true;
      changed = true;
    }
    if (_remoteRendererReady && remote != null) {
      // Always re-attach when the stream object changes.
      if (_remoteRenderer.srcObject?.id != remote.id || !_remoteAttached) {
        _remoteRenderer.srcObject = remote;
        _remoteAttached = true;
        changed = true;
      }
      // For web video calls, make sure renderer is unmuted.
      if (kIsWeb) {
        try {
          _remoteRenderer.muted = false;
        } catch (_) {}
      }
    }
    if (changed && mounted) setState(() {});
  }

  void _watchCall() {
    _callSubscription = widget.service.watchCall(_call.id).listen(
      (call) {
        if (!mounted || _closing) return;
        final wasActive = _mode == _CallScreenMode.active;
        setState(() {
          _call = call;
          switch (call.status) {
            case VoiceCallStatus.accepted:
            case VoiceCallStatus.connecting:
              if (_mode != _CallScreenMode.active &&
                  _mode != _CallScreenMode.connecting) {
                _mode = _CallScreenMode.connecting;
              }
              break;
            case VoiceCallStatus.connected:
              _mode = _CallScreenMode.active;
              break;
            case VoiceCallStatus.calling:
            case VoiceCallStatus.ringing:
            case VoiceCallStatus.declined:
            case VoiceCallStatus.cancelled:
            case VoiceCallStatus.ended:
            case VoiceCallStatus.missed:
            case VoiceCallStatus.failed:
              break;
          }
        });

        switch (call.status) {
          case VoiceCallStatus.accepted:
          case VoiceCallStatus.connecting:
          case VoiceCallStatus.connected:
            _stopRingtone();
            _incomingTimeout?.cancel();
            break;
          case VoiceCallStatus.declined:
          case VoiceCallStatus.cancelled:
          case VoiceCallStatus.ended:
          case VoiceCallStatus.missed:
          case VoiceCallStatus.failed:
            _stopRingtone();
            _incomingTimeout?.cancel();
            _durationTimer?.cancel();
            unawaited(widget.service.cleanup());
            _dismiss();
            return;
          case VoiceCallStatus.calling:
          case VoiceCallStatus.ringing:
            break;
        }

        if (call.status == VoiceCallStatus.connected && !wasActive) {
          _startedAt ??= call.connectedAt ?? DateTime.now();
          _startDurationTimer();
        }
        _attachMediaStreams();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        _showError('Call status could not be updated: $error');
      },
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _playIncomingRingtone() {
    _ringTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(SystemSound.play(SystemSoundType.alert));
      // SystemSoundType.alert is silent on some Android builds, so vibrate as
      // a fallback to make sure the receiver notices the incoming call.
      unawaited(HapticFeedback.vibrate());
    });
  }

  void _stopRingtone() {
    _ringTimer?.cancel();
    _ringTimer = null;
  }

  void _startDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        final start = _startedAt ?? DateTime.now();
        _duration = DateTime.now().difference(start);
      });
    });
  }

  String get _statusText {
    switch (_call.status) {
      case VoiceCallStatus.calling:
        return _isVideo ? 'Video calling' : 'Calling';
      case VoiceCallStatus.ringing:
        return _isVideo ? 'Incoming video call' : 'Ringing';
      case VoiceCallStatus.accepted:
        return 'Call accepted';
      case VoiceCallStatus.connecting:
        return 'Connecting';
      case VoiceCallStatus.connected:
        return 'Connected';
      case VoiceCallStatus.declined:
        return 'Call declined';
      case VoiceCallStatus.cancelled:
        return 'Call cancelled';
      case VoiceCallStatus.ended:
        return 'Call ended';
      case VoiceCallStatus.missed:
        return 'Missed call';
      case VoiceCallStatus.failed:
        return 'Connection failed';
    }
  }

  String get _durationText {
    final minutes = _duration.inMinutes
        .remainder(60)
        .toString()
        .padLeft(2, '0');
    final seconds = _duration.inSeconds
        .remainder(60)
        .toString()
        .padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> _accept() async {
    if (_actionInProgress || _closing) return;
    setState(() => _actionInProgress = true);
    try {
      await widget.service.acceptCall(_call);
      _incomingTimeout?.cancel();
      _attachMediaStreams();
    } catch (error) {
      if (mounted) _showError(error.toString());
    } finally {
      if (mounted) setState(() => _actionInProgress = false);
    }
  }

  Future<void> _decline() async {
    if (_actionInProgress || _closing) return;
    setState(() => _actionInProgress = true);
    try {
      await widget.service.declineCall(_call);
    } catch (error) {
      if (mounted) _showError(error.toString());
    } finally {
      if (mounted) setState(() => _actionInProgress = false);
    }
  }

  Future<void> _cancelOrEnd() async {
    if (_actionInProgress || _closing) return;
    setState(() => _actionInProgress = true);
    try {
      if (_mode == _CallScreenMode.outgoing &&
          (_call.status == VoiceCallStatus.calling ||
              _call.status == VoiceCallStatus.ringing)) {
        await widget.service.cancelCall(_call);
      } else {
        await widget.service.endCall(_call);
      }
    } catch (error) {
      if (mounted) _showError(error.toString());
    } finally {
      if (mounted) setState(() => _actionInProgress = false);
    }
  }

  /// Ends/declines the current call before leaving the screen so the
  /// microphone/camera and peer connection are always released.
  Future<void> _hangUp() async {
    if (_closing) return;
    setState(() => _closing = true);
    _stopRingtone();
    _incomingTimeout?.cancel();
    try {
      switch (_mode) {
        case _CallScreenMode.incoming:
          await widget.service.declineCall(_call);
          break;
        case _CallScreenMode.outgoing:
          if (_call.status == VoiceCallStatus.calling ||
              _call.status == VoiceCallStatus.ringing) {
            await widget.service.cancelCall(_call);
          } else {
            await widget.service.endCall(_call);
          }
          break;
        case _CallScreenMode.connecting:
        case _CallScreenMode.active:
          await widget.service.endCall(_call);
          break;
      }
    } catch (error) {
      if (mounted) _showError(error.toString());
    } finally {
      await widget.service.cleanup();
      _dismiss();
    }
  }

  void _dismiss() {
    if (!mounted) return;
    _closing = true;
    _stopRingtone();
    _incomingTimeout?.cancel();
    _durationTimer?.cancel();
    _mediaAttachTimer?.cancel();
    Navigator.of(context).pop();
  }

  Future<void> _toggleMute() async {
    final next = !_muted;
    try {
      await widget.service.setMuted(next);
      if (mounted) setState(() => _muted = next);
    } catch (error) {
      if (mounted) _showError(error.toString());
    }
  }

  Future<void> _toggleSpeaker() async {
    final next = !_speakerOn;
    try {
      await widget.service.setSpeakerphone(next);
      if (_isVideo && kIsWeb && _remoteRendererReady) {
        try {
          await _remoteRenderer.setVolume(next ? 1.0 : 0.55);
        } catch (_) {}
      }
      if (mounted) setState(() => _speakerOn = next);
    } catch (error) {
      if (mounted) _showError(error.toString());
    }
  }

  Future<void> _toggleVideo() async {
    final next = !_videoEnabled;
    try {
      await widget.service.setVideoEnabled(next);
      if (mounted) setState(() => _videoEnabled = next);
    } catch (error) {
      if (mounted) _showError(error.toString());
    }
  }

  Future<void> _switchCamera() async {
    try {
      await widget.service.switchCamera();
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) _showError(error.toString());
    }
  }

  @override
  void dispose() {
    _stopRingtone();
    _incomingTimeout?.cancel();
    _durationTimer?.cancel();
    _mediaAttachTimer?.cancel();
    _callSubscription?.cancel();
    _localRenderer.srcObject = null;
    _remoteRenderer.srcObject = null;
    unawaited(_localRenderer.dispose());
    unawaited(_remoteRenderer.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCaller = widget.currentUserId == _call.callerId;
    final name = isCaller ? _call.receiverName : _call.callerName;
    final photo = isCaller ? _call.receiverPhoto : _call.callerPhoto;
    final busy = _actionInProgress || _closing;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _closing) return;
        unawaited(_hangUp());
      },
      child: Scaffold(
        backgroundColor: AppColors.primaryDark,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          elevation: 0,
          automaticallyImplyLeading: false,
          title: Text(_isVideo ? 'Video call' : 'Voice call'),
          centerTitle: true,
        ),
        body: SafeArea(
          child: _isVideo
              ? _buildVideoLayout(name: name, photo: photo, busy: busy)
              : _buildVoiceLayout(name: name, photo: photo, busy: busy),
        ),
      ),
    );
  }

  Widget _buildVoiceLayout({
    required String name,
    required String? photo,
    required bool busy,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
          child: Column(
            children: [
              const Spacer(),
              ProfilePhotoAvatar(radius: 62, photoUrl: photo),
              const SizedBox(height: 22),
              Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _mode == _CallScreenMode.active ? _durationText : _statusText,
                style: const TextStyle(color: Colors.white70, fontSize: 17),
              ),
              const Spacer(),
              _buildControls(busy: busy, video: false),
              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideoLayout({
    required String name,
    required String? photo,
    required bool busy,
  }) {
    final showRemote = _remoteAttached && _remoteRenderer.srcObject != null;
    final showLocal = _localAttached && _localRenderer.srcObject != null;

    return Stack(
      children: [
        Positioned.fill(
          child: showRemote
              ? RTCVideoView(
                  _remoteRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                )
              : Container(
                  color: Colors.black,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ProfilePhotoAvatar(radius: 54, photoUrl: photo),
                        const SizedBox(height: 16),
                        Text(
                          name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _mode == _CallScreenMode.active
                              ? _durationText
                              : _statusText,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
        if (showLocal)
          Positioned(
            right: 16,
            top: 16,
            width: 120,
            height: 170,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                color: Colors.black54,
                child: _videoEnabled
                    ? RTCVideoView(
                        _localRenderer,
                        mirror: widget.service.isFrontCamera,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      )
                    : const Center(
                        child: Icon(
                          Icons.videocam_off,
                          color: Colors.white70,
                          size: 36,
                        ),
                      ),
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          top: 12,
          child: _mode == _CallScreenMode.active
              ? Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _durationText,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 24,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildControls(busy: busy, video: true),
          ),
        ),
      ],
    );
  }

  Widget _buildControls({required bool busy, required bool video}) {
    if (_mode == _CallScreenMode.incoming) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _CallButton(
            icon: Icons.call_end,
            label: 'Decline',
            color: const Color(0xFFC94A42),
            onTap: busy ? null : _decline,
          ),
          _CallButton(
            icon: video ? Icons.videocam : Icons.call,
            label: 'Accept',
            color: AppColors.primary,
            onTap: busy ? null : _accept,
          ),
        ],
      );
    }

    if (_mode == _CallScreenMode.active) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _CallButton(
                icon: _muted ? Icons.mic_off : Icons.mic,
                label: _muted ? 'Unmute' : 'Mute',
                color: Colors.white24,
                onTap: _toggleMute,
                foregroundColor: Colors.white,
              ),
              if (video)
                _CallButton(
                  icon: _videoEnabled ? Icons.videocam : Icons.videocam_off,
                  label: _videoEnabled ? 'Camera off' : 'Camera on',
                  color: Colors.white24,
                  onTap: _toggleVideo,
                  foregroundColor: Colors.white,
                ),
              if (video)
                _CallButton(
                  icon: Icons.cameraswitch,
                  label: 'Switch',
                  color: Colors.white24,
                  onTap: _switchCamera,
                  foregroundColor: Colors.white,
                ),
              _CallButton(
                icon: _speakerOn ? Icons.volume_up : Icons.volume_down,
                label: 'Speaker',
                color: Colors.white24,
                onTap: _toggleSpeaker,
                foregroundColor: Colors.white,
              ),
            ],
          ),
          const SizedBox(height: 24),
          _CallButton(
            icon: Icons.call_end,
            label: 'End',
            color: const Color(0xFFC94A42),
            onTap: busy ? null : _cancelOrEnd,
          ),
        ],
      );
    }

    if (_mode == _CallScreenMode.connecting) {
      return _CallButton(
        icon: Icons.call_end,
        label: 'End',
        color: const Color(0xFFC94A42),
        onTap: busy ? null : _cancelOrEnd,
      );
    }

    return _CallButton(
      icon: Icons.call_end,
      label: 'Cancel',
      color: const Color(0xFFC94A42),
      onTap: busy ? null : _cancelOrEnd,
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.foregroundColor = Colors.white,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 68,
              height: 68,
              child: Icon(
                icon,
                color: onTap == null ? Colors.white38 : foregroundColor,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: Colors.white)),
      ],
    );
  }
}
