/// Payload for an OpenIM voice room invitation card (`customType: 903`).
class VoiceRoomInfo {
  const VoiceRoomInfo({
    required this.roomID,
    required this.title,
    required this.creatorUserID,
    this.groupID,
    required this.startTime,
    this.status = 'ongoing',
  });

  static const int customType = 903;

  final String roomID;
  final String title;
  final String creatorUserID;
  final String? groupID;
  final int startTime; // epoch millis
  final String status;

  Map<String, dynamic> toCustomPayload() => {
        'customType': customType,
        'data': {
          'roomID': roomID,
          'title': title,
          'creatorUserID': creatorUserID,
          if (groupID != null) 'groupID': groupID,
          'startTime': startTime,
          'status': status,
        },
      };

  factory VoiceRoomInfo.fromDataMap(Map<String, dynamic> data) => VoiceRoomInfo(
        roomID: (data['roomID'] ?? data['meetingID'] ?? '').toString(),
        title: (data['title'] ?? '语音房').toString(),
        creatorUserID: (data['creatorUserID'] ?? '').toString(),
        groupID: data['groupID']?.toString(),
        startTime: (data['startTime'] as num?)?.toInt() ?? 0,
        status: (data['status'] ?? 'ongoing').toString(),
      );
}

enum VoiceRoomRole { host, speaker, audience }

/// Snapshot of a participant rendered in `VoiceRoomPage`.
class VoiceRoomParticipant {
  const VoiceRoomParticipant({
    required this.identity,
    required this.name,
    this.faceUrl,
    required this.isLocal,
    required this.role,
    required this.micEnabled,
    this.isSpeaking = false,
    this.handRaised = false,
  });

  final String identity;
  final String name;
  final String? faceUrl;
  final bool isLocal;
  final VoiceRoomRole role;
  final bool micEnabled;
  final bool isSpeaking;
  final bool handRaised;

  bool get onStage => role == VoiceRoomRole.host || role == VoiceRoomRole.speaker;
}

/// Real-time in-room text chat message sent over LiveKit DataChannel.
class VoiceRoomChatMessage {
  const VoiceRoomChatMessage({
    required this.senderID,
    required this.senderName,
    required this.text,
    required this.timestamp,
    this.isHost = false,
    this.isSelf = false,
  });

  final String senderID;
  final String senderName;
  final String text;
  final int timestamp; // epoch millis
  final bool isHost;
  final bool isSelf;
}
