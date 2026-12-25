import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../event_bridge.dart';

/// Pure [ChangeNotifier] controller for a single chat conversation.
///
/// Messages are stored **newest-first** (index 0 is the latest message) so they
/// plug directly into `ListView.builder(reverse: true)`.
class ChatController extends ChangeNotifier {
  ChatController({
    required this.conversationID,
    this.userID,
    this.groupID,
    String? selfUserID,
    this.pageSize = 30,
    UIKitEventBridge? eventBridge,
  }) : selfUserID = selfUserID ?? OpenIM.iMManager.userID {
    if (eventBridge != null) {
      _newMsgSub = eventBridge.newMessages.listen((msg) {
        if (_belongsToThisConversation(msg)) onRecvNewMessage(msg);
      });
      _revokedSub = eventBridge.revokedMessages.listen((info) {
        final id = info.clientMsgID;
        if (id != null) _markRevoked(id);
      });
      _deletedSub = eventBridge.deletedMessages.listen((msg) {
        final id = msg.clientMsgID;
        if (id != null) _removeByClientMsgID(id);
      });
      _readReceiptSub = eventBridge.c2cReadReceipts.listen(_applyReadReceipts);
      _inputStatusSub = eventBridge.inputStatusChanged.listen((data) {
        if (!_disposed && data.conversationID == conversationID) {
          peerTyping.value = (data.platformIDs?.isNotEmpty ?? false);
        }
      });
    }
  }

  final String conversationID;
  final String? userID;
  final String? groupID;
  final String selfUserID;
  final int pageSize;

  final List<Message> _messages = [];
  final ValueNotifier<bool> isSending = ValueNotifier<bool>(false);
  final ValueNotifier<int> scrollToBottomTick = ValueNotifier<int>(0);
  final ValueNotifier<Message?> quotingMessage = ValueNotifier<Message?>(null);
  final ValueNotifier<bool> peerTyping = ValueNotifier<bool>(false);

  StreamSubscription<Message>? _newMsgSub;
  StreamSubscription<RevokedInfo>? _revokedSub;
  StreamSubscription<Message>? _deletedSub;
  StreamSubscription<List<ReadReceiptInfo>>? _readReceiptSub;
  StreamSubscription<InputStatusChangedData>? _inputStatusSub;

  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _disposed = false;
  Object? _error;

  List<Message> get messages => List.unmodifiable(_messages);
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => _hasMore;
  Object? get error => _error;

  bool isSelf(Message msg) => msg.sendID == selfUserID;

  Future<void> loadInitial() async {
    if (_disposed) return;
    _isLoading = true;
    _error = null;
    _safeNotify();

    try {
      final res = await OpenIM.iMManager.messageManager
          .getAdvancedHistoryMessageList(
        conversationID: conversationID,
        count: pageSize,
      );
      if (_disposed) return;
      final fetched = res.messageList ?? const <Message>[];
      _messages
        ..clear()
        ..addAll(fetched.reversed);
      _hasMore = !(res.isEnd ?? fetched.length < pageSize);
    } catch (e) {
      if (_disposed) return;
      _error = e;
    } finally {
      if (!_disposed) {
        _isLoading = false;
        _safeNotify();
      }
    }
  }

  Future<void> loadMore() async {
    if (_disposed || _isLoading || _isLoadingMore || !_hasMore) return;
    if (_messages.isEmpty) return;

    _isLoadingMore = true;
    _safeNotify();

    try {
      final oldest = _messages.last;
      final res = await OpenIM.iMManager.messageManager
          .getAdvancedHistoryMessageList(
        conversationID: conversationID,
        startMsg: oldest,
        count: pageSize,
      );
      if (_disposed) return;

      final fetched = res.messageList ?? const <Message>[];
      final existingIds = _messages
          .map((m) => m.clientMsgID)
          .whereType<String>()
          .toSet();
      for (final msg in fetched.reversed) {
        final id = msg.clientMsgID;
        if (id == null || existingIds.add(id)) {
          _messages.add(msg);
        }
      }
      _hasMore = !(res.isEnd ?? fetched.length < pageSize);
    } catch (e) {
      if (_disposed) return;
      _error = e;
    } finally {
      if (!_disposed) {
        _isLoadingMore = false;
        _safeNotify();
      }
    }
  }

  void setQuoteMessage(Message? message) {
    if (_disposed) return;
    quotingMessage.value = message;
  }

  void clearQuoteMessage() => setQuoteMessage(null);

  Future<void> sendText(
    String text, {
    OfflinePushInfo? offlinePushInfo,
  }) async {
    final trimmed = text.trim();
    if (_disposed || trimmed.isEmpty) return;

    final quote = quotingMessage.value;
    if (quote != null) quotingMessage.value = null;

    await _sendDraft(
      () => quote != null
          ? OpenIM.iMManager.messageManager.createQuoteMessage(
              text: trimmed,
              quoteMsg: quote,
            )
          : OpenIM.iMManager.messageManager.createTextMessage(text: trimmed),
      offlinePushInfo: offlinePushInfo ??
          OfflinePushInfo(title: 'New Message', desc: trimmed),
    );
  }

  Future<void> sendImage(
    String imagePath, {
    OfflinePushInfo? offlinePushInfo,
  }) async {
    await sendImages([imagePath], offlinePushInfo: offlinePushInfo);
  }

  /// Inserts all selected image drafts into the list immediately, triggers a
  /// single scroll-to-bottom, and then uploads/sends them sequentially.
  Future<void> sendImages(
    List<String> imagePaths, {
    OfflinePushInfo? offlinePushInfo,
  }) async {
    final cleanPaths = imagePaths
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (_disposed || cleanPaths.isEmpty) return;

    final pushInfo =
        offlinePushInfo ?? OfflinePushInfo(title: 'New Message', desc: '[图片]');
    final drafts = <Message>[];

    for (final path in cleanPaths) {
      try {
        final draft = await OpenIM.iMManager.messageManager
            .createImageMessageFromFullPath(imagePath: path);
        if (_disposed) return;
        draft.status = MessageStatus.sending;
        _messages.insert(0, draft);
        drafts.add(draft);
      } catch (e, stack) {
        debugPrint('ChatController.sendImages draft failed: $e\n$stack');
      }
    }

    if (drafts.isEmpty || _disposed) return;
    _safeNotify();
    scrollToBottomTick.value++;

    isSending.value = true;
    try {
      for (final draft in drafts) {
        if (_disposed) break;
        await _uploadAndSendDraft(draft, offlinePushInfo: pushInfo);
      }
    } finally {
      if (!_disposed) isSending.value = false;
    }
  }

  Future<void> sendFile({
    required String filePath,
    required String fileName,
    OfflinePushInfo? offlinePushInfo,
  }) async {
    final cleanPath = filePath.trim();
    final cleanName = fileName.trim();
    if (_disposed || cleanPath.isEmpty || cleanName.isEmpty) return;

    await _sendDraft(
      () => OpenIM.iMManager.messageManager.createFileMessageFromFullPath(
        filePath: cleanPath,
        fileName: cleanName,
      ),
      offlinePushInfo: offlinePushInfo ??
          OfflinePushInfo(title: 'New Message', desc: '[文件] $cleanName'),
    );
  }

  Future<void> sendVoice({
    required String soundPath,
    required int duration,
    OfflinePushInfo? offlinePushInfo,
  }) async {
    final cleanPath = soundPath.trim();
    if (_disposed || cleanPath.isEmpty || duration <= 0) return;

    await _sendDraft(
      () => OpenIM.iMManager.messageManager.createSoundMessageFromFullPath(
        soundPath: cleanPath,
        duration: duration,
      ),
      offlinePushInfo: offlinePushInfo ??
          OfflinePushInfo(title: 'New Message', desc: '[语音]'),
    );
  }

  Future<void> sendAtText(
    String text, {
    required List<String> atUserIDList,
    List<AtUserInfo> atUserInfoList = const [],
    OfflinePushInfo? offlinePushInfo,
  }) async {
    final trimmed = text.trim();
    if (_disposed || trimmed.isEmpty) return;

    final quote = quotingMessage.value;
    if (quote != null) quotingMessage.value = null;

    await _sendDraft(
      () => OpenIM.iMManager.messageManager.createTextAtMessage(
        text: trimmed,
        atUserIDList: atUserIDList,
        atUserInfoList: atUserInfoList,
        quoteMessage: quote,
      ),
      offlinePushInfo: offlinePushInfo ??
          OfflinePushInfo(title: 'New Message', desc: trimmed),
    );
  }

  Future<void> sendLocation({
    required double latitude,
    required double longitude,
    required String description,
    OfflinePushInfo? offlinePushInfo,
  }) async {
    if (_disposed) return;

    await _sendDraft(
      () => OpenIM.iMManager.messageManager.createLocationMessage(
        latitude: latitude,
        longitude: longitude,
        description: description,
      ),
      offlinePushInfo: offlinePushInfo ??
          OfflinePushInfo(title: 'New Message', desc: '[位置]'),
    );
  }

  Future<void> _sendDraft(
    Future<Message> Function() createDraft, {
    required OfflinePushInfo offlinePushInfo,
  }) async {
    isSending.value = true;
    try {
      final draft = await createDraft();
      if (_disposed) return;

      draft.status = MessageStatus.sending;
      _messages.insert(0, draft);
      _safeNotify();
      scrollToBottomTick.value++;

      await _uploadAndSendDraft(draft, offlinePushInfo: offlinePushInfo);
    } catch (e, stack) {
      debugPrint('ChatController._sendDraft failed: $e\n$stack');
      if (!_disposed) _error = e;
    } finally {
      if (!_disposed) isSending.value = false;
    }
  }

  Future<void> _uploadAndSendDraft(
    Message draft, {
    required OfflinePushInfo offlinePushInfo,
  }) async {
    try {
      final sent = await OpenIM.iMManager.messageManager.sendMessage(
        message: draft,
        userID: userID,
        groupID: groupID,
        offlinePushInfo: offlinePushInfo,
      );
      if (_disposed) return;

      _replaceByClientMsgID(draft.clientMsgID, sent);
      _safeNotify();
    } catch (e, stack) {
      debugPrint('ChatController._uploadAndSendDraft failed: $e\n$stack');
      if (_disposed) return;
      _error = e;
      draft.status = MessageStatus.failed;
      _safeNotify();
    }
  }

  Future<void> revokeMessage(Message message) async {
    final id = message.clientMsgID;
    if (_disposed || id == null) return;

    await OpenIM.iMManager.messageManager.revokeMessage(
      conversationID: conversationID,
      clientMsgID: id,
    );
    if (_disposed) return;

    _markRevoked(id);
  }

  Future<void> deleteMessage(Message message) async {
    final id = message.clientMsgID;
    if (_disposed || id == null) return;

    await OpenIM.iMManager.messageManager.deleteMessageFromLocalStorage(
      conversationID: conversationID,
      clientMsgID: id,
    );
    if (_disposed) return;

    _removeByClientMsgID(id);
  }

  Future<void> retrySend(
    Message message, {
    OfflinePushInfo? offlinePushInfo,
  }) async {
    if (_disposed || message.status != MessageStatus.failed) return;

    isSending.value = true;
    message.status = MessageStatus.sending;
    _safeNotify();

    try {
      final sent = await OpenIM.iMManager.messageManager.sendMessage(
        message: message,
        userID: userID,
        groupID: groupID,
        offlinePushInfo: offlinePushInfo ??
            OfflinePushInfo(
              title: 'New Message',
              desc: message.textElem?.content ?? '',
            ),
      );
      if (_disposed) return;

      _replaceByClientMsgID(message.clientMsgID, sent);
      _safeNotify();
    } catch (e) {
      if (_disposed) return;
      _error = e;
      message.status = MessageStatus.failed;
      _safeNotify();
    } finally {
      if (!_disposed) isSending.value = false;
    }
  }

  /// Appends a newly received message pushed by the SDK listener.
  void onRecvNewMessage(Message message) {
    if (_disposed) return;
    final id = message.clientMsgID;
    if (id != null && _messages.any((m) => m.clientMsgID == id)) {
      _replaceByClientMsgID(id, message);
    } else {
      _messages.insert(0, message);
    }
    _safeNotify();
  }

  bool _belongsToThisConversation(Message msg) {
    if (groupID != null && groupID!.isNotEmpty) {
      return msg.groupID == groupID;
    }
    if (userID != null && userID!.isNotEmpty) {
      return msg.sendID == userID || msg.recvID == userID;
    }
    return false;
  }

  void _applyReadReceipts(List<ReadReceiptInfo> receipts) {
    if (_disposed) return;
    var changed = false;
    for (final r in receipts) {
      final ids = r.msgIDList;
      if (ids == null || ids.isEmpty) continue;
      for (final msg in _messages) {
        if (msg.clientMsgID != null &&
            ids.contains(msg.clientMsgID) &&
            msg.isRead != true) {
          msg.isRead = true;
          changed = true;
        }
      }
    }
    if (changed) _safeNotify();
  }

  void _markRevoked(String id) {
    final idx = _messages.indexWhere((m) => m.clientMsgID == id);
    if (idx >= 0) {
      _messages[idx].contentType = MessageType.revokeMessageNotification;
      _safeNotify();
    }
  }

  void _removeByClientMsgID(String id) {
    final before = _messages.length;
    _messages.removeWhere((m) => m.clientMsgID == id);
    if (_messages.length != before) {
      _safeNotify();
    }
  }

  void _replaceByClientMsgID(String? id, Message replacement) {
    if (id == null) return;
    final idx = _messages.indexWhere((m) => m.clientMsgID == id);
    if (idx >= 0) {
      _messages[idx] = replacement;
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _newMsgSub?.cancel();
    _revokedSub?.cancel();
    _deletedSub?.cancel();
    _readReceiptSub?.cancel();
    _inputStatusSub?.cancel();
    isSending.dispose();
    scrollToBottomTick.dispose();
    quotingMessage.dispose();
    peerTyping.dispose();
    super.dispose();
  }
}
