import 'package:cloud_firestore/cloud_firestore.dart';

enum VoiceCallStatus {
  calling,
  ringing,
  accepted,
  connecting,
  connected,
  declined,
  cancelled,
  ended,
  missed,
  failed,
}

class VoiceCall {
  const VoiceCall({
    required this.id,
    required this.conversationId,
    required this.callerId,
    required this.callerName,
    required this.callerPhoto,
    required this.receiverId,
    required this.receiverName,
    required this.receiverPhoto,
    required this.status,
    required this.createdAt,
    this.callType = 'voice',
    this.acceptedAt,
    this.connectedAt,
    this.endedAt,
    this.endedBy,
    this.durationSeconds,
  });

  final String id;
  final String conversationId;
  final String callerId;
  final String callerName;
  final String? callerPhoto;
  final String receiverId;
  final String receiverName;
  final String? receiverPhoto;
  final VoiceCallStatus status;
  final DateTime createdAt;
  final String callType;
  final DateTime? acceptedAt;
  final DateTime? connectedAt;
  final DateTime? endedAt;
  final String? endedBy;
  final int? durationSeconds;

  bool get isVideo => callType == 'video';

  bool get isParticipant => callerId.isNotEmpty && receiverId.isNotEmpty;

  static VoiceCallStatus statusFromString(String? value) {
    return VoiceCallStatus.values.firstWhere(
      (status) => status.name == value,
      orElse: () => VoiceCallStatus.failed,
    );
  }

  static DateTime _dateTimeFromValue(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.now();
  }

  factory VoiceCall.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data() ?? const <String, dynamic>{};
    DateTime? optionalDate(String key) {
      final value = data[key];
      if (value is Timestamp) return value.toDate();
      if (value is DateTime) return value;
      return null;
    }

    return VoiceCall(
      id: document.id,
      conversationId: data['conversationId'] as String? ?? '',
      callerId: data['callerId'] as String? ?? '',
      callerName: data['callerName'] as String? ?? 'Unknown caller',
      callerPhoto: data['callerPhoto'] as String?,
      receiverId: data['receiverId'] as String? ?? '',
      receiverName: data['receiverName'] as String? ?? 'Unknown user',
      receiverPhoto: data['receiverPhoto'] as String?,
      status: statusFromString(data['status'] as String?),
      createdAt: _dateTimeFromValue(data['createdAt']),
      callType: data['callType'] as String? ?? 'voice',
      acceptedAt: optionalDate('acceptedAt'),
      connectedAt: optionalDate('connectedAt'),
      endedAt: optionalDate('endedAt'),
      endedBy: data['endedBy'] as String?,
      durationSeconds: data['durationSeconds'] is int
          ? data['durationSeconds'] as int
          : null,
    );
  }
}
