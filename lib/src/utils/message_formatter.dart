import 'dart:convert';

import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

/// Shared formatting helpers for message previews, bubbles, and notifications.
class MessageFormatter {
  MessageFormatter._();

  /// Returns true for system / notification messages rendered as centered tips.
  static bool isNotification(Message msg) {
    final type = msg.contentType ?? 0;
    return type >= MessageType.notificationBegin;
  }

  /// Formats a human-readable summary for a conversation row or tip line.
  static String formatNotification(Message msg, {bool isSelf = false}) {
    switch (msg.contentType) {
      case MessageType.revokeMessageNotification:
        return isSelf ? '你撤回了一条消息' : '对方撤回了一条消息';
      case MessageType.friendAddedNotification:
      case MessageType.friendApplicationApprovedNotification:
        return '你们已成为好友';
      case MessageType.friendRemarkSetNotification:
        return '已修改好友备注';
      case MessageType.groupCreatedNotification:
        return '群聊已创建';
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
      case MessageType.groupMutedNotification:
        return '已开启全员禁言';
      case MessageType.groupCancelMutedNotification:
        return '已关闭全员禁言';
      case MessageType.groupOwnerTransferredNotification:
        return '群主已转让';
      case MessageType.dismissGroupNotification:
        return '群聊已解散';
      case MessageType.burnAfterReadingNotification:
        return '已变更阅后即焚设置';
      default:
        return '';
    }
  }

  /// Replaces raw `@AtAllTag` and `@userID` tokens with readable display names.
  static String formatAtText(Message msg) {
    var text = msg.atTextElem?.text ?? '';
    text = text.replaceAll('@AtAllTag', '@所有人');
    final infoList = msg.atTextElem?.atUsersInfo;
    if (infoList != null) {
      for (final u in infoList) {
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
        return '[文件]';
      case MessageType.location:
        return '[位置]';
      case MessageType.card:
        return '[名片]';
      case MessageType.merger:
        return '[聊天记录]';
      case MessageType.customFace:
        return '[表情]';
      case MessageType.custom:
        return msg.customElem?.description?.trim().isNotEmpty == true
            ? msg.customElem!.description!
            : '[自定义消息]';
      default:
        return '';
    }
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
      case MessageType.custom:
        return msg.customElem?.description?.trim().isNotEmpty == true
            ? msg.customElem!.description!
            : '[自定义消息]';
      default:
        return '[暂不支持的消息类型]';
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
