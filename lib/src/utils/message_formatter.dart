import 'dart:convert';

import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

/// Shared formatting helpers for message previews, bubbles, and notifications.
class MessageFormatter {
  MessageFormatter._();

  /// Returns true for system / notification messages rendered as centered tips.
  static bool isNotification(Message msg) {
    if (parseGroupLiveTip(msg) != null) return true;
    final type = msg.contentType ?? 0;
    return type >= MessageType.notificationBegin;
  }

  /// Formats a human-readable summary for a conversation row or tip line.
  static String formatNotification(Message msg, {bool isSelf = false}) {
    final liveTip = parseGroupLiveTip(msg);
    if (liveTip != null) return liveTip.text;
    switch (msg.contentType) {
      case MessageType.revokeMessageNotification:
        if (isSelf) return '你撤回了一条消息';
        if (msg.groupID?.isNotEmpty == true) {
          final nick = msg.senderNickname?.trim() ?? '';
          if (nick.isNotEmpty) return '"$nick"撤回了一条消息';
        }
        return '对方撤回了一条消息';
      case MessageType.friendAddedNotification:
      case MessageType.friendApplicationApprovedNotification:
        return '你们已成为好友';
      case MessageType.friendApplicationRejectedNotification:
        return '对方拒绝了好友申请';
      case MessageType.friendApplicationNotification:
        return '收到新的好友申请';
      case MessageType.friendDeletedNotification:
        return '已删除好友';
      case MessageType.friendRemarkSetNotification:
        return '已修改好友备注';
      case MessageType.blackAddedNotification:
        return '已加入黑名单';
      case MessageType.blackDeletedNotification:
        return '已移出黑名单';
      case MessageType.groupCreatedNotification:
        return '群聊已创建';
      case MessageType.groupInfoSetNotification:
        return '群信息已修改';
      case MessageType.joinGroupApplicationNotification:
        return '收到新的入群申请';
      case MessageType.groupApplicationAcceptedNotification:
        return '入群申请已通过';
      case MessageType.groupApplicationRejectedNotification:
        return '入群申请已拒绝';
      case MessageType.memberInvitedNotification:
      case MessageType.memberEnterNotification:
        return '新成员加入群聊';
      case MessageType.memberQuitNotification:
        return '有成员退出了群聊';
      case MessageType.memberKickedNotification:
        return '有成员被移出群聊';
      case MessageType.groupInfoSetNameNotification:
        return '群名称已修改';
      case MessageType.groupInfoSetAnnouncementNotification:
        return '群公告已更新';
      case MessageType.groupMemberMutedNotification:
        return _formatGroupMemberMuted(msg);
      case MessageType.groupMemberCancelMutedNotification:
        return _formatGroupMemberCancelMuted(msg);
      case MessageType.groupMutedNotification:
        return _formatGroupMuted(msg, muted: true);
      case MessageType.groupCancelMutedNotification:
        return _formatGroupMuted(msg, muted: false);
      case MessageType.groupMemberInfoChangedNotification:
        return '群成员信息已变更';
      case MessageType.groupMemberSetToAdminNotification:
        return '有成员被设为管理员';
      case MessageType.groupMemberSetToOrdinaryUserNotification:
        return '有成员被取消管理员';
      case MessageType.groupOwnerTransferredNotification:
        return '群主已转让';
      case MessageType.dismissGroupNotification:
        return '群聊已解散';
      case MessageType.burnAfterReadingNotification:
        return _formatBurnAfterReading(msg, isSelf: isSelf);
      case MessageType.oaNotification:
        return _formatNotificationDetail(msg, fallback: '收到一条系统通知');
      case MessageType.businessNotification:
        return _formatNotificationDetail(msg, fallback: '收到一条业务通知');
      case MessageType.conversationChangeNotification:
      case MessageType.userInfoUpdatedNotification:
        // Silent state-sync notifications; do not render chat tip rows.
        return '';
      default:
        return '';
    }
  }

  static String _formatNotificationDetail(
    Message msg, {
    required String fallback,
  }) {
    final defaultTips = msg.notificationElem?.defaultTips?.trim();
    if (defaultTips != null && defaultTips.isNotEmpty) return defaultTips;
    final detail = msg.notificationElem?.detail?.trim();
    if (detail != null && detail.isNotEmpty) {
      try {
        final decoded = jsonDecode(detail);
        if (decoded is Map) {
          final text = decoded['text'] ??
              decoded['notificationName'] ??
              decoded['title'] ??
              decoded['msg'];
          if (text != null && text.toString().trim().isNotEmpty) {
            return text.toString().trim();
          }
        }
      } catch (_) {}
    }
    return fallback;
  }

  static Map<String, dynamic>? _decodeDetailMap(Message msg) {
    final detail = msg.notificationElem?.detail?.trim();
    if (detail == null || detail.isEmpty) return null;
    try {
      final decoded = jsonDecode(detail);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  static String? _memberDisplayName(dynamic raw) {
    if (raw is! Map) return null;
    final uid = (raw['userID'] ?? '').toString().trim();
    final selfId = OpenIM.iMManager.userID;
    if (uid.isNotEmpty && selfId.isNotEmpty && uid == selfId) return '你';
    final nick = (raw['nickname'] ?? '').toString().trim();
    if (nick.isNotEmpty) return nick;
    return uid.isNotEmpty ? uid : null;
  }

  static String? _formatMuteSeconds(dynamic raw) {
    final seconds = (raw is num) ? raw.toInt() : int.tryParse('$raw');
    if (seconds == null || seconds <= 0) return null;
    if (seconds % 86400 == 0) return '${seconds ~/ 86400} 天';
    if (seconds % 3600 == 0) return '${seconds ~/ 3600} 小时';
    if (seconds % 60 == 0) return '${seconds ~/ 60} 分钟';
    return '$seconds 秒';
  }

  static String _formatGroupMemberMuted(Message msg) {
    final map = _decodeDetailMap(msg);
    if (map == null) return '有成员被禁言';
    final op = _memberDisplayName(map['opUser']);
    final target = _memberDisplayName(map['mutedUser']);
    final duration = _formatMuteSeconds(map['mutedSeconds']);
    if (op != null && target != null) {
      if (duration != null) return '$op 将 $target 禁言了 $duration';
      return '$op 将 $target 禁言';
    }
    if (target != null) {
      if (duration != null) return '$target 被禁言了 $duration';
      return '$target 被禁言';
    }
    return '有成员被禁言';
  }

  static String _formatGroupMemberCancelMuted(Message msg) {
    final map = _decodeDetailMap(msg);
    if (map == null) return '有成员被解除禁言';
    final op = _memberDisplayName(map['opUser']);
    final target = _memberDisplayName(map['mutedUser']);
    if (op != null && target != null) return '$op 解除了 $target 的禁言';
    if (target != null) return '$target 的禁言已解除';
    return '有成员被解除禁言';
  }

  static String _formatGroupMuted(Message msg, {required bool muted}) {
    final map = _decodeDetailMap(msg);
    final op = map != null ? _memberDisplayName(map['opUser']) : null;
    if (op != null) {
      return muted ? '$op 开启了全员禁言' : '$op 关闭了全员禁言';
    }
    return muted ? '已开启全员禁言' : '已关闭全员禁言';
  }

  static String _formatBurnAfterReading(Message msg, {bool isSelf = false}) {
    final map = _decodeDetailMap(msg);
    if (map == null) return '已变更阅后即焚设置';
    final actor = isSelf ? '你' : '对方';
    final isPrivate = map['isPrivate'];
    if (isPrivate == true) {
      final duration = _formatMuteSeconds(map['burnDuration']);
      if (duration != null) return '$actor开启了阅后即焚（已读 $duration 后销毁）';
      return '$actor开启了阅后即焚';
    }
    if (isPrivate == false) return '$actor关闭了阅后即焚';
    return '已变更阅后即焚设置';
  }

  /// Replaces raw `@AtAllTag` and `@userID` tokens with readable display names.
  static String formatAtText(Message msg) {
    var text = msg.atTextElem?.text ?? '';
    text = text.replaceAll('@AtAllTag', '@所有人');
    final infoList = msg.atTextElem?.atUsersInfo;
    if (infoList != null) {
      final sorted = List<AtUserInfo>.from(infoList)
        ..sort((a, b) =>
            (b.atUserID?.length ?? 0).compareTo(a.atUserID?.length ?? 0));
      for (final u in sorted) {
        final uid = u.atUserID;
        final nick = u.groupNickname;
        if (uid != null &&
            uid.isNotEmpty &&
            nick != null &&
            nick.isNotEmpty) {
          text = text.replaceAll('@$uid', '@$nick');
        }
      }
    }
    return text;
  }

  /// Parses a conversation draft string (plain text or demo's `{"text":"..."}` JSON).
  static String parseDraftText(String? raw) {
    final value = raw ?? '';
    if (value.isEmpty) return '';
    if (value.startsWith('{')) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map && decoded['text'] != null) {
          return decoded['text'].toString();
        }
      } catch (_) {}
    }
    return value;
  }

  /// Formats a single-line preview string for conversation list rows.
  static String previewText(ConversationInfo info) {
    final draft = parseDraftText(info.draftText).trim();
    if (draft.isNotEmpty) {
      return '[草稿] $draft';
    }
    final msg = info.latestMsg;
    if (msg == null) return '';

    if (isNotification(msg)) {
      final isSelf = msg.sendID != null && msg.sendID == OpenIM.iMManager.userID;
      final tip = formatNotification(msg, isSelf: isSelf);
      return tip.isEmpty ? '' : '[$tip]';
    }

    final isSelf = msg.sendID != null && msg.sendID == OpenIM.iMManager.userID;
    final body = switch (msg.contentType) {
      MessageType.text => msg.textElem?.content ?? '',
      MessageType.atText => formatAtText(msg),
      MessageType.quote => msg.quoteElem?.text ?? '',
      MessageType.picture => '[图片]',
      MessageType.voice => '[语音]',
      MessageType.video => '[视频]',
      MessageType.file => '[文件]',
      MessageType.location => '[位置]',
      MessageType.card => '[名片]',
      MessageType.merger => '[聊天记录]',
      MessageType.customFace => '[表情]',
      MessageType.advancedText =>
        (msg.advancedTextElem?.text?.trim() ?? '').isNotEmpty
            ? msg.advancedTextElem!.text!.trim()
            : '[富文本消息]',
      MessageType.custom || MessageType.customMsgNotTriggerConversation => () {
        final liveTip = parseGroupLiveTip(msg);
        if (liveTip != null) return liveTip.text;
        final call = parseCallMessage(msg);
        if (call != null) return formatCallPreview(call, isSelf: isSelf);
        final meeting = parseMeetingMessage(msg);
        if (meeting != null) return '[会议] ${meeting.title}';
        final voiceRoom = parseVoiceRoomMessage(msg);
        if (voiceRoom != null) return '[语音房] ${voiceRoom.title}';
        return msg.customElem?.description?.trim().isNotEmpty == true
            ? msg.customElem!.description!
            : '[自定义消息]';
      }(),
      _ => '',
    };
    if (body.isEmpty) return '';

    final sender = msg.senderNickname?.trim() ?? '';
    if (info.isGroupChat &&
        !isSelf &&
        sender.isNotEmpty &&
        parseGroupLiveTip(msg) == null) {
      return '$sender: $body';
    }
    return body;
  }

  /// Extracts displayable text for a chat bubble body.
  static String bubbleText(Message msg) {
    switch (msg.contentType) {
      case MessageType.text:
        return msg.textElem?.content ?? '';
      case MessageType.atText:
        return formatAtText(msg);
      case MessageType.quote:
        return msg.quoteElem?.text ?? '';
      case MessageType.picture:
        return '[图片]';
      case MessageType.voice:
        return '[语音]';
      case MessageType.video:
        return '[视频]';
      case MessageType.file:
        return '[文件] ${msg.fileElem?.fileName ?? ''}'.trim();
      case MessageType.location:
        return '[位置]';
      case MessageType.card:
        return '[名片]';
      case MessageType.merger:
        return '[聊天记录]';
      case MessageType.customFace:
        return '[表情]';
      case MessageType.advancedText:
        final text = msg.advancedTextElem?.text?.trim() ?? '';
        return text.isNotEmpty ? text : '[富文本消息]';
      case MessageType.custom:
      case MessageType.customMsgNotTriggerConversation:
        final call = parseCallMessage(msg);
        if (call != null) {
          final isSelf =
              msg.sendID != null && msg.sendID == OpenIM.iMManager.userID;
          return formatCallPreview(call, isSelf: isSelf);
        }
        final meeting = parseMeetingMessage(msg);
        if (meeting != null) {
          return '[会议] ${meeting.title}';
        }
        final voiceRoom = parseVoiceRoomMessage(msg);
        if (voiceRoom != null) {
          return '[语音房] ${voiceRoom.title}';
        }
        return msg.customElem?.description?.trim().isNotEmpty == true
            ? msg.customElem!.description!
            : '[自定义消息]';
      default:
        return '[暂不支持的消息类型]';
    }
  }

  /// Extracts a remote image URL from a `FaceElem.data` field if present.
  static String? parseFaceUrl(FaceElem? elem) {
    final raw = elem?.data?.trim();
    if (raw == null || raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    if (raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final url = decoded['url']?.toString().trim();
          if (url != null &&
              (url.startsWith('http://') || url.startsWith('https://'))) {
            return url;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// Parses Telegram-style forwarding provenance stored in `msg.ex['forwardFrom']`.
  static ({
    String userID,
    String nickname,
    String? groupID,
    int sendTime,
  })? parseForwardSource(Message msg) {
    final raw = msg.ex?.trim() ?? '';
    if (raw.isEmpty || !raw.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final ff = decoded['forwardFrom'];
      if (ff is! Map) return null;
      final userID = (ff['userID'] ?? '').toString().trim();
      final nickname = (ff['nickname'] ?? '').toString().trim();
      final groupID = ff['groupID']?.toString().trim();
      final sendTime = (ff['sendTime'] as num?)?.toInt() ?? 0;
      if (userID.isEmpty && nickname.isEmpty) return null;
      return (
        userID: userID,
        nickname: nickname,
        groupID: (groupID != null && groupID.isNotEmpty) ? groupID : null,
        sendTime: sendTime,
      );
    } catch (_) {
      return null;
    }
  }

  /// Parses an OpenIM meeting invitation card custom message (`customType == 902`).
  static ({
    String meetingID,
    String title,
    String creatorUserID,
    String? groupID,
    int startTime,
    String status,
  })? parseMeetingMessage(Message msg) {
    if (msg.contentType != MessageType.custom) return null;
    final raw = msg.customElem?.data;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (decoded['customType'] != 902) return null;
      final data = decoded['data'];
      if (data is! Map) return null;
      final meetingID = data['meetingID']?.toString() ?? '';
      if (meetingID.isEmpty) return null;
      return (
        meetingID: meetingID,
        title: (data['title'] ?? '会议').toString(),
        creatorUserID: (data['creatorUserID'] ?? '').toString(),
        groupID: data['groupID']?.toString(),
        startTime: (data['startTime'] as num?)?.toInt() ?? 0,
        status: (data['status'] ?? 'ongoing').toString(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Parses an OpenIM voice room invitation card custom message (`customType == 903`).
  static ({
    String roomID,
    String title,
    String creatorUserID,
    String? groupID,
    int startTime,
    String status,
  })? parseVoiceRoomMessage(Message msg) {
    if (msg.contentType != MessageType.custom) return null;
    final raw = msg.customElem?.data;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (decoded['customType'] != 903) return null;
      final data = decoded['data'];
      if (data is! Map) return null;
      final roomID = (data['roomID'] ?? data['meetingID'] ?? '').toString();
      if (roomID.isEmpty) return null;
      return (
        roomID: roomID,
        title: (data['title'] ?? '语音房').toString(),
        creatorUserID: (data['creatorUserID'] ?? '').toString(),
        groupID: data['groupID']?.toString(),
        startTime: (data['startTime'] as num?)?.toInt() ?? 0,
        status: (data['status'] ?? 'ongoing').toString(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Custom message type for silent online-only group live state signals.
  static const int groupLiveSignalCustomType = 904;

  /// Custom message type for persisted centered group live system tips.
  static const int groupLiveTipCustomType = 905;

  /// Parses a persisted group live system tip (`customType == 905`).
  static ({
    String text,
    String groupID,
    String meetingID,
    String title,
    String kind,
    String event,
    String creatorUserID,
    int startTime,
  })? parseGroupLiveTip(Message msg) {
    if (msg.contentType != MessageType.custom) return null;
    final raw = msg.customElem?.data;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (decoded['customType'] != groupLiveTipCustomType) return null;
      final data = decoded['data'];
      if (data is! Map) return null;
      final text = (data['text'] ?? '').toString().trim();
      if (text.isEmpty) return null;
      return (
        text: text,
        groupID: (data['groupID'] ?? '').toString(),
        meetingID: (data['meetingID'] ?? '').toString(),
        title: (data['title'] ?? '').toString(),
        kind: (data['kind'] ?? 'meeting').toString(),
        event: (data['event'] ?? '').toString(),
        creatorUserID: (data['creatorUserID'] ?? '').toString(),
        startTime: (data['startTime'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// Parses an online-only group live state change signal (`customType == 904`).
  static ({
    String groupID,
    String meetingID,
    String title,
    String kind,
    String status,
    String creatorUserID,
    int startTime,
    int participantCount,
  })? parseGroupLiveSignal(Message msg) {
    if (msg.contentType != MessageType.custom) return null;
    final raw = msg.customElem?.data;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (decoded['customType'] != groupLiveSignalCustomType) return null;
      final data = decoded['data'];
      if (data is! Map) return null;
      final groupID = (data['groupID'] ?? '').toString().trim();
      final meetingID = (data['meetingID'] ?? '').toString().trim();
      if (groupID.isEmpty || meetingID.isEmpty) return null;
      return (
        groupID: groupID,
        meetingID: meetingID,
        title: (data['title'] ?? '').toString(),
        kind: (data['kind'] ?? 'meeting').toString(),
        status: (data['status'] ?? '').toString(),
        creatorUserID: (data['creatorUserID'] ?? '').toString(),
        startTime: (data['startTime'] as num?)?.toInt() ?? 0,
        participantCount: (data['participantCount'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// Parses an OpenIM call-history custom message (`customType == 901`).
  static ({String state, String type, int duration})? parseCallMessage(
    Message msg,
  ) {
    if (msg.contentType != MessageType.custom) return null;
    final raw = msg.customElem?.data;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (decoded['customType'] != 901) return null;
      final data = decoded['data'];
      if (data is! Map) return null;
      final state = data['state']?.toString() ?? '';
      final type = data['type']?.toString() ?? 'audio';
      final duration = (data['duration'] as num?)?.toInt() ?? 0;
      return (state: state, type: type, duration: duration);
    } catch (_) {
      return null;
    }
  }

  /// Formats a parsed call-history record into a compact display label.
  static String formatCallPreview(
    ({String state, String type, int duration}) call, {
    bool isSelf = false,
  }) {
    final isVideo = call.type == 'video';
    switch (call.state) {
      case 'cancel':
        return isSelf ? '已取消' : '对方已取消';
      case 'beCanceled':
        return isSelf ? '对方已取消' : '对方已取消';
      case 'reject':
        return isSelf ? '已拒绝' : '对方已拒绝';
      case 'beRejected':
        return '对方已拒绝';
      case 'timeout':
        return isSelf ? '对方无应答' : '未接听';
      case 'hangup':
      case 'beHangup':
        if (call.duration > 0) {
          final m = (call.duration ~/ 60).toString().padLeft(2, '0');
          final s = (call.duration % 60).toString().padLeft(2, '0');
          return '通话时长 $m:$s';
        }
        return isVideo ? '[视频通话]' : '[语音通话]';
      default:
        return isVideo ? '[视频通话]' : '[语音通话]';
    }
  }

  static String formatFileSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Parses OpenIM location `description` (plain text or JSON `{name, addr}`).
  static ({String title, String? subtitle}) parseLocation(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return (title: '位置信息', subtitle: null);
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          final name = decoded['name']?.toString().trim() ?? '';
          final addr = decoded['addr']?.toString().trim() ?? '';
          if (name.isNotEmpty || addr.isNotEmpty) {
            return (
              title: name.isNotEmpty ? name : addr,
              subtitle: (name.isNotEmpty && addr.isNotEmpty) ? addr : null,
            );
          }
        }
      } catch (_) {}
    }
    return (title: trimmed, subtitle: null);
  }

  static String formatDuration(int? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static const _weekdays = [
    '星期一',
    '星期二',
    '星期三',
    '星期四',
    '星期五',
    '星期六',
    '星期日',
  ];

  /// Formats a message timestamp as `HH:mm:ss` for per-bubble labels.
  static String formatClockTime(int? millis) {
    if (millis == null || millis <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  /// WeChat-style timestamp formatting:
  /// - Today: `HH:mm`
  /// - Yesterday: `昨天 HH:mm`
  /// - Within 7 days: `星期X HH:mm`
  /// - Same year: `M月d日` (or `M月d日 HH:mm` when [showTimeForOlder] is true)
  /// - Earlier year: `yyyy年M月d日` (or with `HH:mm`)
  static String formatTime(int? millis, {bool showTimeForOlder = false}) {
    if (millis == null || millis <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diffDays = today.difference(target).inDays;

    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final hm = '$hh:$mm';

    if (diffDays == 0) return hm;
    if (diffDays == 1) return '昨天 $hm';
    if (diffDays > 1 && diffDays < 7) {
      return '${_weekdays[dt.weekday - 1]} $hm';
    }
    if (dt.year == now.year) {
      final date = '${dt.month}月${dt.day}日';
      return showTimeForOlder ? '$date $hm' : date;
    }
    final date = '${dt.year}年${dt.month}月${dt.day}日';
    return showTimeForOlder ? '$date $hm' : date;
  }
}
