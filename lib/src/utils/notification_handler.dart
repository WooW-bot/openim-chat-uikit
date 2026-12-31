import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../event_bridge.dart';
import 'message_formatter.dart';

/// Lightweight foreground message notification handler (zero extra dependencies).
///
/// Mirrors OpenIM's standard filter pipeline (skips self messages, typing,
/// system notifications, global/conversation DND, and duplicates) and triggers
/// [SystemSoundType.alert] + [HapticFeedback.mediumImpact] by default.
class UIKitNotificationHandler {
  UIKitNotificationHandler({
    this.eventBridge,
    this.onNotify,
    this.isSyncing,
  });

  final UIKitEventBridge? eventBridge;
  final void Function(Message message)? onNotify;
  final bool Function()? isSyncing;

  StreamSubscription<Message>? _sub;
  final Set<String> _notifiedIds = {};

  void start() {
    final bridge = eventBridge ?? UIKitEventBridge.instance;
    _sub?.cancel();
    _sub = bridge.newMessages.listen(_handleMessage);
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
  }

  Future<void> _handleMessage(Message msg) async {
    if (isSyncing?.call() == true) return;
    if ((OpenIM.iMManager.userInfo.globalRecvMsgOpt ?? 0) != 0) return;
    if (msg.attachedInfoElem?.notSenderNotificationPush == true) return;
    if (msg.sendID == OpenIM.iMManager.userID) return;

    final type = msg.contentType ?? 0;
    if (type == MessageType.typing) return;
    if (MessageFormatter.parseGroupLiveSignal(msg) != null) return;
    if (MessageFormatter.parseGroupLiveTip(msg) != null) return;
    if (type >= MessageType.notificationBegin &&
        type != MessageType.oaNotification) {
      return;
    }

    final id = msg.clientMsgID;
    if (id != null && !_notifiedIds.add(id)) return;
    if (_notifiedIds.length > 500) {
      _notifiedIds.clear();
      if (id != null) _notifiedIds.add(id);
    }

    final sourceID =
        msg.sessionType == ConversationType.single ? msg.sendID : msg.groupID;
    if (sourceID != null && sourceID.isNotEmpty && msg.sessionType != null) {
      try {
        final conv = await OpenIM.iMManager.conversationManager
            .getOneConversation(
          sourceID: sourceID,
          sessionType: msg.sessionType!,
        );
        if ((conv.recvMsgOpt ?? 0) != 0) return;
      } catch (_) {}
    }

    if (onNotify != null) {
      onNotify!(msg);
    } else {
      await SystemSound.play(SystemSoundType.alert);
      await HapticFeedback.mediumImpact();
    }
  }
}
