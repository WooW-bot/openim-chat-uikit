import 'dart:async';

import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

/// Lightweight broadcast event bridge between `OpenIM.iMManager` listeners
/// and `openim_chat_uikit` controllers.
///
/// Call [install] once after `OpenIM.iMManager.initSDK(...)`. Controllers
/// subscribe automatically when created with `bindEvents: true` (or passed an
/// explicit [UIKitEventBridge]).
class UIKitEventBridge {
  UIKitEventBridge();

  static final UIKitEventBridge instance = UIKitEventBridge();

  final _conversationsChanged =
      StreamController<List<ConversationInfo>>.broadcast();
  final _totalUnreadChanged = StreamController<int>.broadcast();
  final _newMessages = StreamController<Message>.broadcast();
  final _revokedMessages = StreamController<RevokedInfo>.broadcast();
  final _deletedMessages = StreamController<Message>.broadcast();

  bool _installed = false;

  bool get isInstalled => _installed;

  Stream<List<ConversationInfo>> get conversationsChanged =>
      _conversationsChanged.stream;
  Stream<int> get totalUnreadChanged => _totalUnreadChanged.stream;
  Stream<Message> get newMessages => _newMessages.stream;
  Stream<RevokedInfo> get revokedMessages => _revokedMessages.stream;
  Stream<Message> get deletedMessages => _deletedMessages.stream;

  /// Registers SDK listeners on [OpenIM.iMManager]. Safe to call multiple times.
  Future<void> install() async {
    if (_installed) return;
    _installed = true;

    await Future.wait([
      OpenIM.iMManager.conversationManager.setConversationListener(
        OnConversationListener(
          onConversationChanged: (list) {
            if (!_conversationsChanged.isClosed) {
              _conversationsChanged.add(list);
            }
          },
          onNewConversation: (list) {
            if (!_conversationsChanged.isClosed) {
              _conversationsChanged.add(list);
            }
          },
          onTotalUnreadMessageCountChanged: (count) {
            if (!_totalUnreadChanged.isClosed) {
              _totalUnreadChanged.add(count);
            }
          },
        ),
      ),
      OpenIM.iMManager.messageManager.setAdvancedMsgListener(
        OnAdvancedMsgListener(
          onRecvNewMessage: (msg) {
            if (!_newMessages.isClosed) _newMessages.add(msg);
          },
          onRecvOfflineNewMessage: (msg) {
            if (!_newMessages.isClosed) _newMessages.add(msg);
          },
          onNewRecvMessageRevoked: (info) {
            if (!_revokedMessages.isClosed) _revokedMessages.add(info);
          },
          onMsgDeleted: (msg) {
            if (!_deletedMessages.isClosed) _deletedMessages.add(msg);
          },
        ),
      ),
    ]);
  }

  /// Disposes internal stream controllers. Only call on full app teardown.
  Future<void> dispose() async {
    _installed = false;
    await Future.wait([
      _conversationsChanged.close(),
      _totalUnreadChanged.close(),
      _newMessages.close(),
      _revokedMessages.close(),
      _deletedMessages.close(),
    ]);
  }
}
