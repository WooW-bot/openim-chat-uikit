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

  /// Formats a single-line preview string for conversation list rows.
  static String previewText(ConversationInfo info) {
    final draft = info.draftText?.trim();
    if (draft != null && draft.isNotEmpty) {
      return '[草稿] $draft';
    }
    final msg = info.latestMsg;
    if (msg == null) return '';

    if (isNotification(msg)) {
      final tip = formatNotification(msg);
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
}
