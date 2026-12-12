import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/marketplace_repository.dart';
import '../data/security_validation.dart';
import '../data/voice_call_service.dart';
import '../models/marketplace_messaging.dart';
import '../models/voice_call.dart';
import '../theme/app_theme.dart';
import 'profile_photo_avatar.dart';
import 'voice_call_screen.dart';

class MarketplaceMessagesPage extends StatelessWidget {
  const MarketplaceMessagesPage({
    super.key,
    required this.conversations,
    required this.isLoading,
    required this.error,
    required this.onRefresh,
    required this.onOpenConversation,
    required this.onDeleteConversation,
    required this.deletingConversationIds,
    required this.currentUserId,
  });

  final List<MarketplaceConversation> conversations;
  final bool isLoading;
  final Object? error;
  final VoidCallback onRefresh;
  final ValueChanged<MarketplaceConversation> onOpenConversation;
  final Future<void> Function(MarketplaceConversation) onDeleteConversation;
  final Set<String> deletingConversationIds;
  final String currentUserId;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Messages',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: isLoading ? null : onRefresh,
                  tooltip: 'Refresh messages',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const Text(
              'Private chats with buyers and vendors.',
              style: TextStyle(color: AppColors.muted),
            ),
            if (isLoading) const LinearProgressIndicator(),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(() {
                final errorText = error.toString().toLowerCase();
                if (errorText.contains('permission-denied') ||
                    errorText.contains('missing or insufficient permissions') ||
                    errorText.contains('permission')) {
                  return 'Messages are unavailable until the Firestore rules allow chat access.';
                }
                return 'Could not load messages.';
              }(), style: const TextStyle(color: Color(0xFF9D4038))),
              TextButton(onPressed: onRefresh, child: const Text('Try again')),
            ] else if (!isLoading && conversations.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Text(
                  'No conversations yet. Open a listing and choose Contact vendor to start a chat.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted),
                ),
              )
            else
              ...conversations.map((conversation) {
                final isBuyer = currentUserId == conversation.buyerUid;
                final otherName = isBuyer
                    ? conversation.vendorLabel
                    : conversation.buyerLabel;
                final otherPhotoUrl = isBuyer
                    ? conversation.vendorPhotoUrl
                    : conversation.buyerPhotoUrl;
                final otherPhotoBytes = isBuyer
                    ? conversation.vendorPhotoBytes
                    : conversation.buyerPhotoBytes;
                return Card(
                  child: ListTile(
                    leading: ProfilePhotoAvatar(
                      radius: 22,
                      photoUrl: otherPhotoUrl,
                      photoBytes: otherPhotoBytes,
                    ),
                    title: Text(
                      otherName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      conversation.lastMessage.isEmpty
                          ? 'No messages yet'
                          : conversation.lastMessage,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Delete conversation',
                          onPressed:
                              deletingConversationIds.contains(conversation.id)
                              ? null
                              : () => onDeleteConversation(conversation),
                          icon: const Icon(Icons.delete_outline),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () => onOpenConversation(conversation),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class MarketplaceConversationDialog extends StatefulWidget {
  const MarketplaceConversationDialog({
    super.key,
    required this.repository,
    required this.conversation,
    required this.currentUserId,
    this.voiceCallService,
  });

  final MarketplaceRepository repository;
  final MarketplaceConversation conversation;
  final String currentUserId;
  final VoiceCallService? voiceCallService;

  @override
  State<MarketplaceConversationDialog> createState() =>
      _MarketplaceConversationDialogState();
}

class _MarketplaceConversationDialogState
    extends State<MarketplaceConversationDialog> {
  final TextEditingController _messageController = TextEditingController();
  Uint8List? _imageBytes;
  String? _imageName;
  Object? _sendError;
  bool _isSending = false;
  bool _startingCall = false;
  VoiceCallService? _ownedVoiceCallService;
  late final Stream<List<MarketplaceMessage>> _messagesStream;
  Stream<List<VoiceCall>>? _callsStream;

  @override
  void initState() {
    super.initState();
    _messagesStream = widget.repository.watchMessages(widget.conversation.id);
    _callsStream = widget.voiceCallService?.watchConversationCalls(
      widget.conversation.id,
    );
  }

  @override
  void dispose() {
    _ownedVoiceCallService?.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final result = await FilePicker.pickFiles(type: FileType.image);
      if (result.isEmpty) return;
      final file = result.single;
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024 ||
          !hasSupportedImageSignature(bytes)) {
        setState(() => _sendError = 'Images must be 5 MB or smaller.');
        return;
      }
      setState(() {
        _imageBytes = bytes;
        _imageName = file.name;
        _sendError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _sendError = error);
    }
  }

  Future<void> _send() async {
    if (_isSending) return;
    setState(() {
      _isSending = true;
      _sendError = null;
    });
    try {
      await widget.repository.sendMessage(
        conversationId: widget.conversation.id,
        text: _messageController.text,
        imageBytes: _imageBytes,
        imageName: _imageName,
      );
      if (!mounted) return;
      _messageController.clear();
      setState(() {
        _imageBytes = null;
        _imageName = null;
      });
    } catch (error) {
      if (mounted) setState(() => _sendError = error);
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _deleteForMe(MarketplaceMessage message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this message?'),
        content: const Text(
          'It will be removed only from your view. The other participant can still see it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete for me'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.deleteMessageForMe(
        conversationId: widget.conversation.id,
        messageId: message.id,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _sendError = error);
    }
  }

  Future<void> _startCall({required bool video}) async {
    if (_startingCall) return;
    // Reuse the caller-owned service from the app shell when it is provided so
    // incoming-call tracking shares one WebRTC session. Otherwise keep a dialog
    // scoped service alive for the duration of the call and dispose it after.
    final ownedService = widget.voiceCallService == null
        ? (_ownedVoiceCallService ??= VoiceCallService())
        : null;
    final voiceCallService = widget.voiceCallService ?? ownedService!;
    final isBuyer = widget.currentUserId == widget.conversation.buyerUid;
    final receiverId = isBuyer
        ? widget.conversation.vendorUid
        : widget.conversation.buyerUid;
    final receiverName = isBuyer
        ? widget.conversation.vendorLabel
        : widget.conversation.buyerLabel;
    final receiverPhoto = isBuyer
        ? widget.conversation.vendorPhotoUrl
        : widget.conversation.buyerPhotoUrl;

    setState(() {
      _startingCall = true;
      _sendError = null;
    });
    try {
      final call = await voiceCallService.startCall(
        conversationId: widget.conversation.id,
        receiverId: receiverId,
        receiverName: receiverName,
        receiverPhoto: receiverPhoto,
        callType: video ? 'video' : 'voice',
      );
      if (!mounted) return;
      await VoiceCallScreen.showOutgoing(
        context: context,
        service: voiceCallService,
        call: call,
        currentUserId: widget.currentUserId,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _sendError = error.toString());
    } finally {
      if (mounted) setState(() => _startingCall = false);
    }
  }

  Future<void> _reportOtherParticipant() async {
    final isBuyer = widget.currentUserId == widget.conversation.buyerUid;
    final targetUserId = isBuyer
        ? widget.conversation.vendorUid
        : widget.conversation.buyerUid;
    final detailsController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Report this user'),
        content: TextField(
          controller: detailsController,
          minLines: 2,
          maxLines: 5,
          maxLength: 2000,
          decoration: const InputDecoration(
            labelText: 'Details (optional)',
            hintText: 'Describe the issue with this conversation.',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit report'),
          ),
        ],
      ),
    );
    final details = detailsController.text.trim();
    detailsController.dispose();
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.reportVendor(
        vendorId: targetUserId,
        reason: 'Inappropriate messages or behavior',
        details: details,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Your report has been submitted for review.'),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _sendError = 'Could not submit report: $error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBuyer = widget.currentUserId == widget.conversation.buyerUid;
    final otherName = isBuyer
        ? widget.conversation.vendorLabel
        : widget.conversation.buyerLabel;
    final otherPhotoUrl = isBuyer
        ? widget.conversation.vendorPhotoUrl
        : widget.conversation.buyerPhotoUrl;
    final otherPhotoBytes = isBuyer
        ? widget.conversation.vendorPhotoBytes
        : widget.conversation.buyerPhotoBytes;
    final myPhotoUrl = isBuyer
        ? widget.conversation.buyerPhotoUrl
        : widget.conversation.vendorPhotoUrl;
    final myPhotoBytes = isBuyer
        ? widget.conversation.buyerPhotoBytes
        : widget.conversation.vendorPhotoBytes;
    return AlertDialog(
      title: Row(
        children: [
          ProfilePhotoAvatar(
            radius: 22,
            photoUrl: otherPhotoUrl,
            photoBytes: otherPhotoBytes,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              otherName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: 'Start voice call',
            onPressed: _startingCall ? null : () => _startCall(video: false),
            icon: _startingCall
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.phone_outlined),
          ),
          IconButton(
            tooltip: 'Start video call',
            onPressed: _startingCall ? null : () => _startCall(video: true),
            icon: const Icon(Icons.videocam_outlined),
          ),
          IconButton(
            tooltip: 'Report this user',
            onPressed: _reportOtherParticipant,
            icon: const Icon(Icons.flag_outlined),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        height: MediaQuery.sizeOf(context).height * 0.62,
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<List<MarketplaceMessage>>(
                stream: _messagesStream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    final errorText = snapshot.error.toString().toLowerCase();
                    final message =
                        errorText.contains('permission-denied') ||
                            errorText.contains(
                              'missing or insufficient permissions',
                            ) ||
                            errorText.contains('permission')
                        ? 'Messages are unavailable until the Firestore rules allow chat access.'
                        : 'Could not load messages.';
                    return Center(child: Text(message));
                  }
                  return StreamBuilder<List<VoiceCall>>(
                    stream: _callsStream,
                    builder: (context, callsSnapshot) {
                      final messages =
                          snapshot.data ?? const <MarketplaceMessage>[];
                      final calls = callsSnapshot.data ?? const <VoiceCall>[];
                      // Merge chat messages and calls into one chronological
                      // thread so the call records appear inside the
                      // conversation itself.
                      final entries = <Object>[...messages, ...calls]
                        ..sort(
                          (a, b) =>
                              _threadTimestamp(a)
                                  .compareTo(_threadTimestamp(b)),
                        );
                      if (entries.isEmpty) {
                        return const Center(
                          child: Text('Start the conversation with a message.'),
                        );
                      }
                      return ListView.builder(
                        reverse: true,
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[entries.length - 1 - index];
                          if (entry is VoiceCall) {
                            return _CallThreadEntry(
                              call: entry,
                              currentUserId: widget.currentUserId,
                            );
                          }
                          final message = entry as MarketplaceMessage;
                          final mine =
                              message.senderUid == widget.currentUserId;
                          final photoUrl = mine ? myPhotoUrl : otherPhotoUrl;
                          final photoBytes = mine
                              ? myPhotoBytes
                              : otherPhotoBytes;
                          return Align(
                            alignment: mine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (!mine) ...[
                                  ProfilePhotoAvatar(
                                    radius: 15,
                                    photoUrl: photoUrl,
                                    photoBytes: photoBytes,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Card(
                                    color: mine
                                        ? AppColors.secondary
                                        : AppColors.background,
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          if (message.imageUrl != null)
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              child: Image.network(
                                                message.imageUrl!,
                                                width: 220,
                                                height: 180,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) =>
                                                    const SizedBox(
                                                      width: 220,
                                                      height: 100,
                                                      child: Center(
                                                        child: Text(
                                                          'Image unavailable',
                                                        ),
                                                      ),
                                                    ),
                                              ),
                                            )
                                          else if (message.imageBytes != null)
                                            Image.memory(
                                              message.imageBytes!,
                                              width: 220,
                                              height: 180,
                                              fit: BoxFit.cover,
                                            ),
                                          if (message.text.isNotEmpty)
                                            ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: 280,
                                              ),
                                              child: Text(message.text),
                                            ),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                TimeOfDay.fromDateTime(
                                                  message.createdAt.toLocal(),
                                                ).format(context),
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  color: Colors.black54,
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Delete for me',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed: () =>
                                                    _deleteForMe(message),
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 17,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                if (mine) ...[
                                  const SizedBox(width: 4),
                                  ProfilePhotoAvatar(
                                    radius: 15,
                                    photoUrl: photoUrl,
                                    photoBytes: photoBytes,
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
            if (_imageBytes != null) ...[
              Row(
                children: [
                  Image.memory(
                    _imageBytes!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_imageName ?? 'Image attached')),
                  IconButton(
                    tooltip: 'Remove image',
                    onPressed: () => setState(() {
                      _imageBytes = null;
                      _imageName = null;
                    }),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ],
            if (_sendError != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Message error: $_sendError',
                  style: const TextStyle(color: Color(0xFF9D4038)),
                ),
              ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Attach image',
                  onPressed: _isSending ? null : _pickImage,
                  icon: const Icon(Icons.image_outlined),
                ),
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    maxLength: 2000,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'Write a message',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                IconButton(
                  tooltip: 'Send message',
                  onPressed: _isSending ? null : _send,
                  icon: _isSending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

DateTime _threadTimestamp(Object entry) {
  if (entry is MarketplaceMessage) return entry.createdAt;
  if (entry is VoiceCall) return entry.createdAt;
  return DateTime.fromMillisecondsSinceEpoch(0);
}

/// A call record rendered inline in the conversation timeline.
class _CallThreadEntry extends StatelessWidget {
  const _CallThreadEntry({required this.call, required this.currentUserId});

  final VoiceCall call;
  final String currentUserId;

  @override
  Widget build(BuildContext context) {
    final incoming = call.receiverId == currentUserId;
    final direction = incoming ? 'Incoming' : 'Outgoing';
    final isProblem =
        call.status == VoiceCallStatus.declined ||
        call.status == VoiceCallStatus.missed ||
        call.status == VoiceCallStatus.cancelled ||
        call.status == VoiceCallStatus.failed;
    final statusLabel = switch (call.status) {
      VoiceCallStatus.calling || VoiceCallStatus.ringing => 'Calling',
      VoiceCallStatus.accepted || VoiceCallStatus.connecting => 'Connecting',
      VoiceCallStatus.connected => 'Connected',
      VoiceCallStatus.ended => 'Ended',
      VoiceCallStatus.missed => 'Missed',
      VoiceCallStatus.declined => 'Declined',
      VoiceCallStatus.cancelled => 'Cancelled',
      VoiceCallStatus.failed => 'Failed',
    };
    final durationSeconds = call.durationSeconds;
    final durationText = durationSeconds != null && durationSeconds > 0
        ? ' • ${Duration(seconds: durationSeconds).inMinutes.remainder(60).toString().padLeft(2, '0')}'
              ':${Duration(seconds: durationSeconds).inSeconds.remainder(60).toString().padLeft(2, '0')}'
        : '';
    final time = TimeOfDay.fromDateTime(call.createdAt.toLocal())
        .format(context);
    final accent = isProblem ? const Color(0xFFC94A42) : AppColors.primary;
    final callLabel = call.isVideo ? 'video call' : 'call';
    final icon = call.isVideo
        ? (incoming ? Icons.videocam : Icons.videocam_outlined)
        : (incoming ? Icons.call_received : Icons.call_made);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isProblem
                      ? const Color(0xFFC94A42)
                      : AppColors.secondary,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: accent,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '$direction $callLabel • $statusLabel$durationText • $time',
                      style: TextStyle(
                        fontSize: 12,
                        color: isProblem
                            ? const Color(0xFF9D4038)
                            : AppColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
