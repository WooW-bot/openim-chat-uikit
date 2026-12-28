import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../event_bridge.dart';
import '../utils/message_formatter.dart';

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
          _updatePeerTyping(data.platformIDs?.isNotEmpty ?? false);
        }
      });
    }
  }

  final String conversationID;
  final String? userID;
  final String? groupID;
  final String selfUserID;
  final int pageSize;

  static const Duration _reEditWindow = Duration(minutes: 5);

  final List<Message> _messages = [];
  final Set<String> _readClientMsgIDs = {};
  final Map<
      String,
      ({
        String text,
        DateTime expiresAt,
        Message? quoteMessage,
        List<AtUserInfo> atUsers,
      })> _revokedEditableText = {};
  final Map<String, Timer> _reEditTimers = {};
  final ValueNotifier<bool> isSending = ValueNotifier<bool>(false);
  final ValueNotifier<int> scrollToBottomTick = ValueNotifier<int>(0);
  final ValueNotifier<int> incomingMessageTick = ValueNotifier<int>(0);
  final ValueNotifier<int> unreadWhileAway = ValueNotifier<int>(0);
  final ValueNotifier<Message?> quotingMessage = ValueNotifier<Message?>(null);
  final ValueNotifier<bool> peerTyping = ValueNotifier<bool>(false);
  final ValueNotifier<Message?> jumpTarget = ValueNotifier<Message?>(null);

  /// Requests the attached `ChatPage` to scroll to and highlight [message].
  void requestJumpToMessage(Message message) {
    if (_disposed) return;
    jumpTarget.value = message;
  }

  /// Updated by the scroll view; when `false`, incoming messages are NOT
  /// auto-marked as read until the user scrolls back near the bottom.
  bool isNearBottom = true;

  /// Number of newest messages inserted at index 0 while scrolled away from
  /// the bottom. Used by [ChatPage] to anchor the `CustomScrollView` center
  /// sliver so incoming messages never shift what the user is reading.
  int pendingNewOffset = 0;

  StreamSubscription<Message>? _newMsgSub;
  StreamSubscription<RevokedInfo>? _revokedSub;
  StreamSubscription<Message>? _deletedSub;
  StreamSubscription<List<ReadReceiptInfo>>? _readReceiptSub;
  StreamSubscription<InputStatusChangedData>? _inputStatusSub;

  Timer? _typingTimeoutTimer;
  Timer? _typingDebounceTimer;
  bool _selfTypingSent = false;
  int _pendingSendCount = 0;
  String? _lastSavedDraft;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _disposed = false;
  Object? _error;

  bool get _isSingleChat => userID != null && userID!.isNotEmpty;

  List<Message> get messages => List.unmodifiable(_messages);
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => _hasMore;
  Object? get error => _error;

  bool isSelf(Message msg) => msg.sendID == selfUserID;

  /// Returns the cached editable payload of a message revoked by the current
  /// user in this session (within 5 minutes), including optional quote and `@`
  /// mention metadata so "重新编辑" restores the full message type.
  ({
    String text,
    DateTime expiresAt,
    Message? quoteMessage,
    List<AtUserInfo> atUsers,
  })? revokedEntryFor(Message msg) {
    final id = msg.clientMsgID;
    if (id == null ||
        !isSelf(msg) ||
        msg.contentType != MessageType.revokeMessageNotification) {
      return null;
    }
    final entry = _revokedEditableText[id];
    if (entry == null) return null;
    if (DateTime.now().isAfter(entry.expiresAt)) {
      _revokedEditableText.remove(id);
      _reEditTimers.remove(id)?.cancel();
      return null;
    }
    return entry;
  }

  /// Returns the original text of a message revoked by the current user in
  /// this session (within 5 minutes) so the UI can show a WeChat-style
  /// "重新编辑" action.
  String? revokedTextFor(Message msg) => revokedEntryFor(msg)?.text;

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

    _beginSend();
    try {
      for (final draft in drafts) {
        if (_disposed) break;
        await _uploadAndSendDraft(draft, offlinePushInfo: pushInfo);
      }
    } finally {
      _endSend();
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

  Future<void> sendVideo({
    required String videoPath,
    required String videoType,
    required int duration,
    required String snapshotPath,
    OfflinePushInfo? offlinePushInfo,
  }) async {
    final cleanVideo = videoPath.trim();
    final cleanSnap = snapshotPath.trim();
    if (_disposed || cleanVideo.isEmpty || cleanSnap.isEmpty) return;

    await _sendDraft(
      () => OpenIM.iMManager.messageManager.createVideoMessageFromFullPath(
        videoPath: cleanVideo,
        videoType: videoType.trim().isNotEmpty ? videoType.trim() : 'mp4',
        duration: duration,
        snapshotPath: cleanSnap,
      ),
      offlinePushInfo: offlinePushInfo ??
          OfflinePushInfo(title: 'New Message', desc: '[视频]'),
    );
  }

  Future<void> sendCard({
    required String userID,
    required String nickname,
    String? faceURL,
    String? ex,
    OfflinePushInfo? offlinePushInfo,
  }) async {
    final cleanId = userID.trim();
    if (_disposed || cleanId.isEmpty) return;
    final displayName = nickname.trim().isNotEmpty ? nickname.trim() : cleanId;

    await _sendDraft(
      () => OpenIM.iMManager.messageManager.createCardMessage(
        userID: cleanId,
        nickname: displayName,
        faceURL: faceURL,
        ex: ex,
      ),
      offlinePushInfo: offlinePushInfo ??
          OfflinePushInfo(title: 'New Message', desc: '[名片] $displayName'),
    );
  }

  /// Sends a custom sticker/emoji message (`115`).
  Future<void> sendFace({
    int index = -1,
    String? data,
    OfflinePushInfo? offlinePushInfo,
  }) async {
    if (_disposed) return;
    await _sendDraft(
      () => OpenIM.iMManager.messageManager.createFaceMessage(
        index: index,
        data: data,
      ),
      offlinePushInfo: offlinePushInfo ??
          OfflinePushInfo(title: 'New Message', desc: '[表情]'),
    );
  }

  /// Sends a generic custom message (`110`).
  Future<void> sendCustom({
    required String data,
    String extension = '',
    String description = '',
    bool isOnlineOnly = false,
    OfflinePushInfo? offlinePushInfo,
  }) async {
    if (_disposed) return;
    final pushInfo = offlinePushInfo ??
        OfflinePushInfo(
          title: 'New Message',
          desc: description.trim().isNotEmpty ? description.trim() : '[自定义消息]',
        );
    if (isOnlineOnly) {
      final draft = await OpenIM.iMManager.messageManager.createCustomMessage(
        data: data,
        extension: extension,
        description: description,
      );
      await OpenIM.iMManager.messageManager.sendMessage(
        message: draft,
        userID: userID,
        groupID: groupID,
        offlinePushInfo: pushInfo,
        isOnlineOnly: true,
      );
      return;
    }

    await _sendDraft(
      () => OpenIM.iMManager.messageManager.createCustomMessage(
        data: data,
        extension: extension,
        description: description,
      ),
      offlinePushInfo: pushInfo,
    );
  }

  /// Sends a merged-forward message (`107`) to the target conversation
  /// (defaults to the current conversation when [targetUserID]/[targetGroupID]
  /// are omitted).
  Future<void> sendMerger({
    required List<Message> messageList,
    required String title,
    List<String>? summaryList,
    String? targetUserID,
    String? targetGroupID,
    OfflinePushInfo? offlinePushInfo,
  }) async {
    if (_disposed || messageList.isEmpty) return;
    final sorted = List<Message>.from(messageList)
      ..sort((a, b) => (a.sendTime ?? 0).compareTo(b.sendTime ?? 0));
    final summaries = summaryList ??
        sorted.take(4).map((m) {
          final sender = m.senderNickname?.trim().isNotEmpty == true
              ? m.senderNickname!.trim()
              : (m.sendID ?? '');
          return '$sender: ${MessageFormatter.bubbleText(m)}';
        }).toList();

    final normTargetUser =
        targetUserID?.isNotEmpty == true ? targetUserID : null;
    final normTargetGroup =
        targetGroupID?.isNotEmpty == true ? targetGroupID : null;
    final hasExplicitTarget = normTargetUser != null || normTargetGroup != null;
    final recvUserID = hasExplicitTarget ? normTargetUser : userID;
    final recvGroupID = hasExplicitTarget ? normTargetGroup : groupID;
    final isSameConversation =
        (recvUserID == userID && recvGroupID == groupID);
    final pushInfo = offlinePushInfo ??
        OfflinePushInfo(title: 'New Message', desc: '[聊天记录] $title');

    if (isSameConversation) {
      await _sendDraft(
        () => OpenIM.iMManager.messageManager.createMergerMessage(
          messageList: sorted,
          title: title,
          summaryList: summaries,
        ),
        offlinePushInfo: pushInfo,
      );
      return;
    }

    final draft = await OpenIM.iMManager.messageManager.createMergerMessage(
      messageList: sorted,
      title: title,
      summaryList: summaries,
    );
    await OpenIM.iMManager.messageManager.sendMessage(
      message: draft,
      userID: recvUserID,
      groupID: recvGroupID,
      offlinePushInfo: pushInfo,
    );
  }

  /// Forwards a single message to [targetUserID] or [targetGroupID]
  /// (defaults to the current conversation when both are omitted).
  Future<void> sendForward({
    required Message message,
    String? targetUserID,
    String? targetGroupID,
    OfflinePushInfo? offlinePushInfo,
  }) async {
    if (_disposed) return;
    final normTargetUser =
        targetUserID?.isNotEmpty == true ? targetUserID : null;
    final normTargetGroup =
        targetGroupID?.isNotEmpty == true ? targetGroupID : null;
    final hasExplicitTarget = normTargetUser != null || normTargetGroup != null;
    final recvUserID = hasExplicitTarget ? normTargetUser : userID;
    final recvGroupID = hasExplicitTarget ? normTargetGroup : groupID;
    final isSameConversation =
        (recvUserID == userID && recvGroupID == groupID);
    final pushInfo = offlinePushInfo ??
        OfflinePushInfo(
          title: 'New Message',
          desc: MessageFormatter.bubbleText(message),
        );

    if (isSameConversation) {
      await _sendDraft(
        () => OpenIM.iMManager.messageManager
            .createForwardMessage(message: message),
        offlinePushInfo: pushInfo,
      );
      return;
    }

    final draft = await OpenIM.iMManager.messageManager
        .createForwardMessage(message: message);
    await OpenIM.iMManager.messageManager.sendMessage(
      message: draft,
      userID: recvUserID,
      groupID: recvGroupID,
      offlinePushInfo: pushInfo,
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
    _beginSend();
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
      _endSend();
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

    _beginSend();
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
              desc: MessageFormatter.bubbleText(message),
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
      _endSend();
    }
  }

  /// Appends a newly received message pushed by the SDK listener.
  void onRecvNewMessage(Message message) {
    if (_disposed || message.contentType == MessageType.typing) return;
    if (!isSelf(message)) {
      _updatePeerTyping(false);
    }
    final id = message.clientMsgID;
    if (id != null && _messages.any((m) => m.clientMsgID == id)) {
      _replaceByClientMsgID(id, message);
      _safeNotify();
    } else {
      _messages.insert(0, message);
      if (!isNearBottom) {
        pendingNewOffset++;
      }
      _safeNotify();
      incomingMessageTick.value++;
      if (!isSelf(message) && !MessageFormatter.isNotification(message)) {
        if (isNearBottom) {
          markConversationRead();
        } else {
          unreadWhileAway.value++;
        }
      }
    }
  }

  /// Collapses the scrolled-up viewport anchor back to the latest message.
  void resetScrollAnchor({bool notify = true}) {
    if (pendingNewOffset == 0) return;
    pendingNewOffset = 0;
    if (notify) _safeNotify();
  }

  /// Clears the scrolled-up new message counter and sends a read receipt.
  void markAllReadAndClearPending() {
    if (_disposed || unreadWhileAway.value == 0) return;
    unreadWhileAway.value = 0;
    markConversationRead();
  }

  /// Marks this conversation as read on the SDK/server and clears group @ flags.
  Future<void> markConversationRead() async {
    try {
      await OpenIM.iMManager.conversationManager
          .markConversationMessageAsRead(conversationID: conversationID);
      if (groupID != null && groupID!.isNotEmpty) {
        await OpenIM.iMManager.conversationManager.setConversation(
          conversationID,
          ConversationReq(groupAtType: GroupAtType.atNormal),
        );
      }
    } catch (e) {
      debugPrint('ChatController.markConversationRead failed: $e');
    }
  }

  /// Reports single-chat typing state with a 1s idle timeout.
  void reportTyping() {
    if (_disposed || !_isSingleChat) return;
    if (!_selfTypingSent) {
      _selfTypingSent = true;
      _sendTypingState(true);
    }
    _typingDebounceTimer?.cancel();
    _typingDebounceTimer = Timer(const Duration(seconds: 1), () {
      if (_selfTypingSent) {
        _selfTypingSent = false;
        _sendTypingState(false);
      }
    });
  }

  void _sendTypingState(bool focus) {
    if (!_isSingleChat) return;
    OpenIM.iMManager.conversationManager
        .changeInputStates(conversationID: conversationID, focus: focus)
        .catchError((Object e) {
      debugPrint('ChatController.changeInputStates failed: $e');
    });
  }

  /// Tracks the initial draft text so [saveDraft] skips redundant writes.
  void seedDraft(String? rawDraft) {
    _lastSavedDraft = MessageFormatter.parseDraftText(rawDraft).trim();
  }

  /// Persists the current draft text (empty string clears it).
  Future<void> saveDraft(String text) async {
    final trimmed = text.trim();
    if (_lastSavedDraft != null && _lastSavedDraft == trimmed) return;
    _lastSavedDraft = trimmed;
    try {
      await OpenIM.iMManager.conversationManager.setConversationDraft(
        conversationID: conversationID,
        draftText: trimmed,
      );
    } catch (e) {
      debugPrint('ChatController.saveDraft failed: $e');
    }
  }

  void _updatePeerTyping(bool typing) {
    _typingTimeoutTimer?.cancel();
    if (peerTyping.value != typing) {
      peerTyping.value = typing;
    }
    if (typing) {
      _typingTimeoutTimer = Timer(const Duration(seconds: 5), () {
        if (!_disposed && peerTyping.value) {
          peerTyping.value = false;
        }
      });
    }
  }

  void _beginSend() {
    _pendingSendCount++;
    if (!_disposed && !isSending.value) {
      isSending.value = true;
    }
  }

  void _endSend() {
    if (_pendingSendCount > 0) _pendingSendCount--;
    if (!_disposed && _pendingSendCount == 0 && isSending.value) {
      isSending.value = false;
    }
  }

  bool _belongsToThisConversation(Message msg) {
    if (groupID != null && groupID!.isNotEmpty) {
      return msg.isGroupChat && msg.groupID == groupID;
    }
    if (userID != null && userID!.isNotEmpty) {
      return msg.isSingleChat &&
          (msg.sendID == userID ||
              (msg.sendID == selfUserID && msg.recvID == userID));
    }
    return false;
  }

  void _applyReadReceipts(List<ReadReceiptInfo> receipts) {
    if (_disposed) return;
    var changed = false;
    for (final r in receipts) {
      if (_isSingleChat &&
          r.userID != null &&
          r.userID!.isNotEmpty &&
          r.userID != userID) {
        continue;
      }
      if (!_isSingleChat &&
          groupID != null &&
          r.groupID != null &&
          r.groupID!.isNotEmpty &&
          r.groupID != groupID) {
        continue;
      }
      final ids = r.msgIDList;
      if (ids == null || ids.isEmpty) continue;
      _readClientMsgIDs.addAll(ids);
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
      final msg = _messages[idx];
      if (isSelf(msg)) {
        final originalText = switch (msg.contentType) {
          MessageType.text => msg.textElem?.content,
          MessageType.atText => MessageFormatter.formatAtText(msg),
          MessageType.quote => msg.quoteElem?.text,
          _ => null,
        };
        if (originalText != null && originalText.isNotEmpty) {
          final atUsers = <AtUserInfo>[];
          if (msg.contentType == MessageType.atText) {
            final infoList = msg.atTextElem?.atUsersInfo;
            if (infoList != null) {
              atUsers.addAll(infoList);
            }
            final atAllTag = OpenIM.iMManager.conversationManager.atAllTag;
            final atList = msg.atTextElem?.atUserList ?? const <String>[];
            if (atList.contains(atAllTag) &&
                !atUsers.any((u) => u.atUserID == atAllTag)) {
              atUsers.add(AtUserInfo(atUserID: atAllTag, groupNickname: '所有人'));
            }
          }
          _revokedEditableText[id] = (
            text: originalText,
            expiresAt: DateTime.now().add(_reEditWindow),
            quoteMessage: msg.contentType == MessageType.quote
                ? msg.quoteElem?.quoteMessage
                : null,
            atUsers: atUsers,
          );
          _reEditTimers.remove(id)?.cancel();
          _reEditTimers[id] = Timer(_reEditWindow, () {
            _reEditTimers.remove(id);
            if (_revokedEditableText.remove(id) != null) {
              _safeNotify();
            }
          });
        }
      }
      msg.contentType = MessageType.revokeMessageNotification;
      _safeNotify();
    }
  }

  void _removeByClientMsgID(String id) {
    final idx = _messages.indexWhere((m) => m.clientMsgID == id);
    if (idx >= 0) {
      _messages.removeAt(idx);
      if (idx < pendingNewOffset) {
        pendingNewOffset--;
      }
      _safeNotify();
    }
  }

  void _replaceByClientMsgID(String? id, Message replacement) {
    if (id == null) return;
    final idx = _messages.indexWhere((m) => m.clientMsgID == id);
    if (idx >= 0) {
      final wasRead = _messages[idx].isRead == true ||
          _readClientMsgIDs.contains(id) ||
          (replacement.clientMsgID != null &&
              _readClientMsgIDs.contains(replacement.clientMsgID));
      if (wasRead && replacement.isRead != true) {
        replacement.isRead = true;
      }
      _messages[idx] = replacement;
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _typingTimeoutTimer?.cancel();
    _typingDebounceTimer?.cancel();
    for (final timer in _reEditTimers.values) {
      timer.cancel();
    }
    _reEditTimers.clear();
    if (_selfTypingSent) {
      _selfTypingSent = false;
      _sendTypingState(false);
    }
    _newMsgSub?.cancel();
    _revokedSub?.cancel();
    _deletedSub?.cancel();
    _readReceiptSub?.cancel();
    _inputStatusSub?.cancel();
    isSending.dispose();
    scrollToBottomTick.dispose();
    incomingMessageTick.dispose();
    unreadWhileAway.dispose();
    quotingMessage.dispose();
    peerTyping.dispose();
    jumpTarget.dispose();
    super.dispose();
  }
}
