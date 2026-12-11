import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  DateTime? _startedAt;
  Duration _duration = Duration.zero;
  bool _muted = false;
  bool _speakerOn = true;
  bool _actionInProgress = false;
  bool _closing = false;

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
    if (_isTerminal) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _dismiss());
      return;
    }
    _watchCall();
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
        return 'Calling';
      case VoiceCallStatus.ringing:
        return 'Ringing';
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
  /// microphone and peer connection are always released.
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
      if (mounted) setState(() => _speakerOn = next);
    } catch (error) {
      if (mounted) _showError(error.toString());
    }
  }

  @override
  void dispose() {
    _stopRingtone();
    _incomingTimeout?.cancel();
    _durationTimer?.cancel();
    _callSubscription?.cancel();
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
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 18,
                ),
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
                      _mode == _CallScreenMode.active
                          ? _durationText
                          : _statusText,
                      style: const TextStyle(color: Colors.white70, fontSize: 17),
                    ),
                    const Spacer(),
                    if (_mode == _CallScreenMode.incoming)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _CallButton(
                            icon: Icons.call_end,
                            label: 'Decline',
                            color: const Color(0xFFC94A42),
                            onTap: busy ? null : _decline,
                          ),
                          _CallButton(
                            icon: Icons.call,
                            label: 'Accept',
                            color: AppColors.primary,
                            onTap: busy ? null : _accept,
                          ),
                        ],
                      )
                    else if (_mode == _CallScreenMode.active)
                      Column(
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
                              _CallButton(
                                icon: _speakerOn
                                    ? Icons.volume_up
                                    : Icons.volume_down,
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
                      )
                    else if (_mode == _CallScreenMode.connecting)
                      _CallButton(
                        icon: Icons.call_end,
                        label: 'End',
                        color: const Color(0xFFC94A42),
                        onTap: busy ? null : _cancelOrEnd,
                      )
                    else
                      _CallButton(
                        icon: Icons.call_end,
                        label: 'Cancel',
                        color: const Color(0xFFC94A42),
                        onTap: busy ? null : _cancelOrEnd,
                      ),
                    const SizedBox(height: 28),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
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
