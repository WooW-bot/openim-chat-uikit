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
  final _onlineOnlyMessages = StreamController<Message>.broadcast();
  final _revokedMessages = StreamController<RevokedInfo>.broadcast();
  final _deletedMessages = StreamController<Message>.broadcast();
  final _c2cReadReceipts = StreamController<List<ReadReceiptInfo>>.broadcast();
  final _inputStatusChanged =
      StreamController<InputStatusChangedData>.broadcast();
  final _friendAdded = StreamController<FriendInfo>.broadcast();
  final _friendDeleted = StreamController<FriendInfo>.broadcast();
  final _friendInfoChanged = StreamController<FriendInfo>.broadcast();
  final _blackAdded = StreamController<BlacklistInfo>.broadcast();
  final _blackDeleted = StreamController<BlacklistInfo>.broadcast();
  final _friendApplicationAdded =
      StreamController<FriendApplicationInfo>.broadcast();
  final _msgSendProgress =
      StreamController<({String clientMsgID, int progress})>.broadcast();
  final _reconnected = StreamController<void>.broadcast();

  bool _installed = false;

  bool get isInstalled => _installed;

  Stream<List<ConversationInfo>> get conversationsChanged =>
      _conversationsChanged.stream;
  Stream<int> get totalUnreadChanged => _totalUnreadChanged.stream;
  Stream<Message> get newMessages => _newMessages.stream;
  Stream<Message> get onlineOnlyMessages => _onlineOnlyMessages.stream;
  Stream<RevokedInfo> get revokedMessages => _revokedMessages.stream;
  Stream<Message> get deletedMessages => _deletedMessages.stream;
  Stream<List<ReadReceiptInfo>> get c2cReadReceipts =>
      _c2cReadReceipts.stream;
  Stream<InputStatusChangedData> get inputStatusChanged =>
      _inputStatusChanged.stream;
  Stream<FriendInfo> get friendAdded => _friendAdded.stream;
  Stream<FriendInfo> get friendDeleted => _friendDeleted.stream;
  Stream<FriendInfo> get friendInfoChanged => _friendInfoChanged.stream;
  Stream<BlacklistInfo> get blackAdded => _blackAdded.stream;
  Stream<BlacklistInfo> get blackDeleted => _blackDeleted.stream;
  Stream<FriendApplicationInfo> get friendApplicationAdded =>
      _friendApplicationAdded.stream;
  Stream<({String clientMsgID, int progress})> get msgSendProgress =>
      _msgSendProgress.stream;
  Stream<void> get reconnected => _reconnected.stream;

  /// Call from the host app's `OnConnectListener.onConnectSuccess` so open
  /// [ChatController] instances automatically reconcile recent messages after
  /// a WebSocket reconnect.
  void notifyReconnected() {
    if (!_reconnected.isClosed) {
      _reconnected.add(null);
    }
  }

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
          onInputStatusChanged: (data) {
            if (!_inputStatusChanged.isClosed) {
              _inputStatusChanged.add(data);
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
          onRecvOnlineOnlyMessage: (msg) {
            if (!_onlineOnlyMessages.isClosed) _onlineOnlyMessages.add(msg);
          },
          onNewRecvMessageRevoked: (info) {
            if (!_revokedMessages.isClosed) _revokedMessages.add(info);
          },
          onMsgDeleted: (msg) {
            if (!_deletedMessages.isClosed) _deletedMessages.add(msg);
          },
          onRecvC2CReadReceipt: (list) {
            if (!_c2cReadReceipts.isClosed) _c2cReadReceipts.add(list);
          },
        ),
      ),
      OpenIM.iMManager.friendshipManager.setFriendshipListener(
        OnFriendshipListener(
          onFriendAdded: (info) {
            if (!_friendAdded.isClosed) _friendAdded.add(info);
          },
          onFriendDeleted: (info) {
            if (!_friendDeleted.isClosed) _friendDeleted.add(info);
          },
          onFriendInfoChanged: (info) {
            if (!_friendInfoChanged.isClosed) _friendInfoChanged.add(info);
          },
          onBlackAdded: (info) {
            if (!_blackAdded.isClosed) _blackAdded.add(info);
          },
          onBlackDeleted: (info) {
            if (!_blackDeleted.isClosed) _blackDeleted.add(info);
          },
          onFriendApplicationAdded: (info) {
            if (!_friendApplicationAdded.isClosed) {
              _friendApplicationAdded.add(info);
            }
          },
        ),
      ),
      Future<void>.microtask(() {
        OpenIM.iMManager.messageManager.setMsgSendProgressListener(
          OnMsgSendProgressListener(
            onProgress: (clientMsgID, progress) {
              if (!_msgSendProgress.isClosed) {
                _msgSendProgress.add(
                  (clientMsgID: clientMsgID, progress: progress),
                );
              }
            },
          ),
        );
      }),
    ]);
  }

  /// Disposes internal stream controllers. Only call on full app teardown.
  Future<void> dispose() async {
    _installed = false;
    await Future.wait([
      _conversationsChanged.close(),
      _totalUnreadChanged.close(),
      _newMessages.close(),
      _onlineOnlyMessages.close(),
      _revokedMessages.close(),
      _deletedMessages.close(),
      _c2cReadReceipts.close(),
      _inputStatusChanged.close(),
      _friendAdded.close(),
      _friendDeleted.close(),
      _friendInfoChanged.close(),
      _blackAdded.close(),
      _blackDeleted.close(),
      _friendApplicationAdded.close(),
      _msgSendProgress.close(),
      _reconnected.close(),
    ]);
  }
}
