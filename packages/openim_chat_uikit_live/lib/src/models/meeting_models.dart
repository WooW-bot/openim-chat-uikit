/// Payload for an OpenIM group meeting card custom message (`customType: 902`).
class MeetingInfo {
  const MeetingInfo({
    required this.meetingID,
    required this.title,
    required this.creatorUserID,
    this.groupID,
    required this.startTime,
    this.status = 'ongoing',
  });

  static const int customType = 902;

  final String meetingID;
  final String title;
  final String creatorUserID;
  final String? groupID;
  final int startTime; // epoch millis
  final String status;

  Map<String, dynamic> toCustomPayload() => {
        'customType': customType,
        'data': {
          'meetingID': meetingID,
          'title': title,
          'creatorUserID': creatorUserID,
          if (groupID != null) 'groupID': groupID,
          'startTime': startTime,
          'status': status,
        },
      };

  factory MeetingInfo.fromDataMap(Map<String, dynamic> data) => MeetingInfo(
        meetingID: (data['meetingID'] ?? '').toString(),
        title: (data['title'] ?? '会议').toString(),
        creatorUserID: (data['creatorUserID'] ?? '').toString(),
        groupID: data['groupID']?.toString(),
        startTime: (data['startTime'] as num?)?.toInt() ?? 0,
        status: (data['status'] ?? 'ongoing').toString(),
      );
}
