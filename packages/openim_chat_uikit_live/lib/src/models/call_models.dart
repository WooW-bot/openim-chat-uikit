/// Wire-compatible signaling constants matching `openim-flutter-demo`.
class CallSignalingType {
  static const int invite = 200;
  static const int accept = 201;
  static const int reject = 202;
  static const int cancel = 203;
  static const int hangup = 204;
  static const int busy = 205;
  static const int callRecord = 901;

  static bool isCallSignal(int? customType) =>
      customType == invite ||
      customType == accept ||
      customType == reject ||
      customType == cancel ||
      customType == hangup ||
      customType == busy;
}

enum CallType { audio, video }

enum CallState {
  idle,
  calling,
  incoming,
  connecting,
  connected,
  ended,
}

/// LiveKit connection credentials returned by the app's token endpoint
/// (e.g. `POST {chatApiUrl}/user/rtc/get_token`).
class CallCertificate {
  const CallCertificate({
    required this.url,
    required this.token,
    required this.roomID,
    this.busyLineUserIDList = const [],
  });

  final String url;
  final String token;
  final String roomID;
  final List<String> busyLineUserIDList;

  factory CallCertificate.fromJson(
    Map<String, dynamic> json, {
    required String roomID,
  }) {
    final url = (json['liveURL'] ?? json['serverUrl'] ?? json['url'] ?? '')
        .toString();
    final token = (json['token'] ?? '').toString();
    final busyRaw = json['busyLineUserIDList'];
    final busy = busyRaw is List
        ? busyRaw.map((e) => e.toString()).toList()
        : const <String>[];
    return CallCertificate(
      url: url,
      token: token,
      roomID: roomID,
      busyLineUserIDList: busy,
    );
  }
}

/// Invitation payload matching `openim-flutter-demo`'s `InvitationInfo`.
class CallInvitation {
  const CallInvitation({
    required this.inviterUserID,
    required this.inviteeUserIDList,
    required this.roomID,
    required this.mediaType,
    this.sessionType = 1,
    this.timeout = 30,
    this.platformID = 1,
    this.groupID,
  });

  final String inviterUserID;
  final List<String> inviteeUserIDList;
  final String roomID;
  final String mediaType; // 'audio' | 'video'
  final int sessionType; // 1 = single
  final int timeout;
  final int platformID;
  final String? groupID;

  CallType get callType =>
      mediaType == 'video' ? CallType.video : CallType.audio;

  Map<String, dynamic> toJson() => {
        'inviterUserID': inviterUserID,
        'inviteeUserIDList': inviteeUserIDList,
        'roomID': roomID,
        'mediaType': mediaType,
        'sessionType': sessionType,
        'timeout': timeout,
        'platformID': platformID,
        if (groupID != null) 'groupID': groupID,
      };

  factory CallInvitation.fromJson(Map<String, dynamic> json) {
    final inviteesRaw = json['inviteeUserIDList'];
    final invitees = inviteesRaw is List
        ? inviteesRaw.map((e) => e.toString()).toList()
        : <String>[];
    return CallInvitation(
      inviterUserID: (json['inviterUserID'] ?? '').toString(),
      inviteeUserIDList: invitees,
      roomID: (json['roomID'] ?? '').toString(),
      mediaType: (json['mediaType'] ?? 'audio').toString(),
      sessionType: (json['sessionType'] as num?)?.toInt() ?? 1,
      timeout: (json['timeout'] as num?)?.toInt() ?? 30,
      platformID: (json['platformID'] as num?)?.toInt() ?? 1,
      groupID: json['groupID']?.toString(),
    );
  }
}
