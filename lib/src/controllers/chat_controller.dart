import 'dart:async';
import 'dart:convert';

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
        if (MessageFormatter.parseGroupLiveSignal(msg) != null) return;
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
      _blackAddSub = eventBridge.blackAdded.listen((info) {
        if (!_disposed && userID != null && info.userID == userID) {
          peerBlacklisted.value = true;
        }
      });
      _blackDelSub = eventBridge.blackDeleted.listen((info) {
        if (!_disposed && userID != null && info.userID == userID) {
          peerBlacklisted.value = false;
        }
      });
      _convChangedSub = eventBridge.conversationsChanged.listen((list) {
        if (!_disposed && _isSingleChat) {
          _applyConversationBurnState(list);
        }
      });
      _progressSub = eventBridge.msgSendProgress.listen((ev) {
        if (_disposed) return;
        if (ev.progress >= 100) {
          _uploadProgress.remove(ev.clientMsgID);
        } else {
          _uploadProgress[ev.clientMsgID] = ev.progress.clamp(0, 99);
        }
        uploadProgressTick.value++;
      });
      _reconnectSub = eventBridge.reconnected.listen((_) {
        if (!_disposed) _reconcileRecentMessages();
      });
    }
  }

  final String conversationID;
  final String? userID;
  final String? groupID;
  final String selfUserID;
  final int pageSize;

  static const Duration _reEditWindow = Duration(minutes: 5);
  static const Duration _ambiguousFailureGrace = Duration(seconds: 2);

  final List<Message> _messages = [];
  final Map<String, Timer> _pendingFailureTimers = {};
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
  final ValueNotifier<bool> peerBlacklisted = ValueNotifier<bool>(false);
  final ValueNotifier<Message?> jumpTarget = ValueNotifier<Message?>(null);
  final ValueNotifier<String?> sendErrorNotice = ValueNotifier<String?>(null);
  final ValueNotifier<int> groupMuteCheckTick = ValueNotifier<int>(0);
  final ValueNotifier<({bool enabled, int burnDuration})> privateChatState =
      ValueNotifier<({bool enabled, int burnDuration})>(
    (enabled: false, burnDuration: 30),
  );
  final ValueNotifier<int> burnRemainingTick = ValueNotifier<int>(0);
  final ValueNotifier<int> uploadProgressTick = ValueNotifier<int>(0);

  final Map<String, int> _uploadProgress = {};
  final Map<String, int> _burnDeadlinesMs = {};
  final Set<String> _pendingBurnIncomingIds = {};
  Timer? _burnTicker;

  /// Returns upload progress (`0..99`) for [msg] while uploading, or `null`.
  int? uploadProgressOf(Message msg) {
    final id = msg.clientMsgID;
    if (id == null) return null;
    return _uploadProgress[id];
  }

  /// Returns remaining seconds before [msg] self-destructs, or `null` if it
  /// is not actively burning.
  int? remainingBurnSeconds(Message msg) {
    final id = msg.clientMsgID;
    if (id == null) return null;
    final deadline = _burnDeadlinesMs[id];
    if (deadline == null) return null;
    final remain = ((deadline - DateTime.now().millisecondsSinceEpoch) / 1000)
        .ceil();
    return remain > 0 ? remain : 0;
  }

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
  StreamSubscription<BlacklistInfo>? _blackAddSub;
  StreamSubscription<BlacklistInfo>? _blackDelSub;
  StreamSubscription<List<ConversationInfo>>? _convChangedSub;
  StreamSubscription<({String clientMsgID, int progress})>? _progressSub;
  StreamSubscription<void>? _reconnectSub;
  bool _reconciling = false;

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
        ..addAll(_restoreOrExpireBurnDeadlines(fetched.reversed));
      _hasMore = !(res.isEnd ?? fetched.length < pageSize);
      if (_isSingleChat) {
        await _refreshPrivateChatState();
      }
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
    if (_disposed || cleanVideo.isEmpty) return;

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
        () async {
          final draft = await OpenIM.iMManager.messageManager
              .createForwardMessage(message: message);
          return _attachForwardSource(draft, message);
        },
        offlinePushInfo: pushInfo,
      );
      return;
    }

    final draft = await OpenIM.iMManager.messageManager
        .createForwardMessage(message: message);
    _attachForwardSource(draft, message);
    await OpenIM.iMManager.messageManager.sendMessage(
      message: draft,
      userID: recvUserID,
      groupID: recvGroupID,
      offlinePushInfo: pushInfo,
    );
  }

  /// Attaches mandatory Telegram-style `forwardFrom` provenance in `draft.ex`.
  /// Preserves the original source if [original] is itself already forwarded.
  Message _attachForwardSource(Message draft, Message original) {
    final existingSource = MessageFormatter.parseForwardSource(original);
    final origUserID = existingSource?.userID ?? (original.sendID?.trim() ?? '');
    final origNickname = existingSource?.nickname ??
        ((original.senderNickname?.trim().isNotEmpty == true)
            ? original.senderNickname!.trim()
            : origUserID);
    final origGroupID = existingSource?.groupID ??
        (original.groupID?.trim().isNotEmpty == true
            ? original.groupID!.trim()
            : null);
    final origSendTime = existingSource?.sendTime ?? (original.sendTime ?? 0);

    Map<String, dynamic> exMap = {};
    final rawEx = draft.ex?.trim() ?? '';
    if (rawEx.startsWith('{')) {
      try {
        final decoded = jsonDecode(rawEx);
        if (decoded is Map) {
          exMap = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    exMap['forwardFrom'] = {
      'userID': origUserID,
      'nickname': origNickname,
      if (origGroupID != null) 'groupID': origGroupID,
      if (origSendTime > 0) 'sendTime': origSendTime,
    };
    draft.ex = jsonEncode(exMap);
    return draft;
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
      _handleSendFailure(draft, e);
    }
  }

  void _handleSendFailure(Message message, Object e) {
    final failedId = message.clientMsgID;
    if (failedId != null && _uploadProgress.remove(failedId) != null) {
      uploadProgressTick.value++;
    }
    final raw = e.toString();
    final lower = raw.toLowerCase();
    final isAmbiguous = failedId != null &&
        !lower.contains('mute') &&
        !raw.contains('禁言') &&
        !lower.contains('black') &&
        !raw.contains('黑名单') &&
        !lower.contains('server error:') &&
        !lower.contains('no such file') &&
        (lower.contains('timeout') ||
            lower.contains('channel closed') ||
            lower.contains('disconnected') ||
            lower.contains('broken pipe') ||
            lower.contains('connection reset'));

    if (isAmbiguous) {
      _pendingFailureTimers.remove(failedId)?.cancel();
      _pendingFailureTimers[failedId] = Timer(_ambiguousFailureGrace, () {
        _pendingFailureTimers.remove(failedId);
        if (_disposed) return;
        final idx = _messages.indexWhere((m) => m.clientMsgID == failedId);
        if (idx < 0 || _messages[idx].status == MessageStatus.succeeded) {
          return;
        }
        _applySendFailure(_messages[idx], e);
      });
      return;
    }

    _applySendFailure(message, e);
  }

  void _applySendFailure(Message message, Object e) {
    _error = e;
    message.status = MessageStatus.failed;
    final raw = e.toString();
    final lower = raw.toLowerCase();
    if (lower.contains('mute') || raw.contains('禁言')) {
      sendErrorNotice.value = '发送失败：当前处于禁言状态';
    } else if (lower.contains('black') || raw.contains('黑名单')) {
      sendErrorNotice.value = '发送失败：对方已拒收或存在黑名单限制';
    } else {
      sendErrorNotice.value = '发送失败，请点击感叹号重试';
    }
    _safeNotify();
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

  Future<void> deleteMessage(Message message) => deleteMessages([message]);

  /// Deletes one or more messages in a single unified SDK batch request and
  /// refreshes the list in a single frame.
  Future<void> deleteMessages(List<Message> messages) async {
    final ids = <String>{};
    final seqs = <int>{};
    for (final m in messages) {
      final id = m.clientMsgID;
      if (id != null && id.isNotEmpty) ids.add(id);
      final seq = m.seq ?? 0;
      if (seq != 0) seqs.add(seq);
    }
    if (_disposed || (ids.isEmpty && seqs.isEmpty)) return;

    await OpenIM.iMManager.messageManager.deleteMessagesFromLocalStorage(
      conversationID: conversationID,
      clientMsgIDs: ids.toList(),
      seqs: seqs.toList(),
    );
    if (_disposed) return;

    for (final id in ids) {
      _burnDeadlinesMs.remove(id);
      _pendingBurnIncomingIds.remove(id);
    }
    if (_burnDeadlinesMs.isEmpty) {
      _burnTicker?.cancel();
      _burnTicker = null;
    }
    _messages.removeWhere(
      (m) =>
          (m.clientMsgID != null && ids.contains(m.clientMsgID)) ||
          ((m.seq ?? 0) != 0 && seqs.contains(m.seq)),
    );
    _safeNotify();
  }

  Future<void> retrySend(
    Message message, {
    OfflinePushInfo? offlinePushInfo,
  }) async {
    if (_disposed || message.status != MessageStatus.failed) return;

    final msgId = message.clientMsgID;
    if (msgId != null) {
      _pendingFailureTimers.remove(msgId)?.cancel();
    }
    _beginSend();
    // WeChat-style retry: immediately move the retried bubble to the bottom
    // with the current timestamp so it spins where it will land once sent
    // (no surprising jump on completion, and matches server seq order).
    message.status = MessageStatus.sending;
    message.sendTime = DateTime.now().millisecondsSinceEpoch;
    if (msgId != null) {
      final oldIdx = _messages.indexWhere((m) => m.clientMsgID == msgId);
      if (oldIdx > 0) {
        final item = _messages.removeAt(oldIdx);
        _messages.insert(0, item);
      }
    }
    _safeNotify();
    scrollToBottomTick.value++;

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
      _handleSendFailure(message, e);
    } finally {
      _endSend();
    }
  }

  /// Appends a newly received message pushed by the SDK listener.
  void onRecvNewMessage(Message message) {
    if (_disposed || message.contentType == MessageType.typing) return;
    final ct = message.contentType ?? 0;
    if (ct == MessageType.groupMutedNotification ||
        ct == MessageType.groupCancelMutedNotification ||
        ct == MessageType.groupMemberMutedNotification ||
        ct == MessageType.groupMemberCancelMutedNotification) {
      groupMuteCheckTick.value++;
    }
    if (ct == MessageType.burnAfterReadingNotification && _isSingleChat) {
      final applied = _applyBurnNotificationDetail(message);
      if (!applied) _refreshPrivateChatState();
    }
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
          _scheduleBurnIfPrivate(message);
        } else {
          unreadWhileAway.value++;
          final mid = message.clientMsgID;
          if (mid != null &&
              mid.isNotEmpty &&
              privateChatState.value.enabled) {
            _pendingBurnIncomingIds.add(mid);
          }
        }
      }
    }
  }

  Future<void> _reconcileRecentMessages() async {
    if (_disposed || _reconciling) return;
    _reconciling = true;
    try {
      final res = await OpenIM.iMManager.messageManager
          .getAdvancedHistoryMessageList(
        conversationID: conversationID,
        count: 20,
      );
      if (_disposed) return;
      final fetched = res.messageList ?? const <Message>[];
      var changed = false;
      for (final m in fetched) {
        final id = m.clientMsgID;
        if (id == null || id.isEmpty) continue;
        final idx = _messages.indexWhere((x) => x.clientMsgID == id);
        if (idx >= 0) {
          final local = _messages[idx];
          final needsUpdate = local.status != m.status ||
              (m.isRead == true && local.isRead != true) ||
              ((local.seq ?? 0) == 0 && (m.seq ?? 0) > 0);
          if (needsUpdate) {
            _replaceByClientMsgID(id, m);
            changed = true;
          }
        } else {
          _messages.add(m);
          changed = true;
        }
      }
      if (changed) {
        _messages.sort(_compareMessagesDesc);
        _safeNotify();
      }
    } catch (_) {
    } finally {
      _reconciling = false;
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
      if (_pendingBurnIncomingIds.isNotEmpty && !_disposed) {
        final pending = _pendingBurnIncomingIds.toList();
        _pendingBurnIncomingIds.clear();
        for (final id in pending) {
          final match =
              _messages.where((m) => m.clientMsgID == id).firstOrNull;
          if (match != null) {
            _scheduleBurnIfPrivate(match);
          }
        }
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
        if (msg.clientMsgID != null && ids.contains(msg.clientMsgID)) {
          final statusNeedsFix = msg.status != MessageStatus.succeeded;
          if (msg.isRead != true || statusNeedsFix) {
            msg.isRead = true;
            if (statusNeedsFix) {
              msg.status = MessageStatus.succeeded;
              _pendingFailureTimers.remove(msg.clientMsgID)?.cancel();
            }
            changed = true;
            _scheduleBurnIfPrivate(msg);
          }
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
    _pendingFailureTimers.remove(id)?.cancel();
    final idx = _messages.indexWhere((m) => m.clientMsgID == id);
    if (idx >= 0) {
      _messages.removeAt(idx);
      if (idx < pendingNewOffset) {
        pendingNewOffset--;
      }
      _safeNotify();
    }
  }

  static int _compareMessagesDesc(Message a, Message b) {
    final aSeq = a.seq ?? 0;
    final bSeq = b.seq ?? 0;
    if (aSeq > 0 && bSeq > 0) {
      return bSeq.compareTo(aSeq);
    }
    final timeCmp = (b.sendTime ?? 0).compareTo(a.sendTime ?? 0);
    if (timeCmp != 0) return timeCmp;
    return bSeq.compareTo(aSeq);
  }

  void _replaceByClientMsgID(String? id, Message replacement) {
    if (id == null) return;
    _pendingFailureTimers.remove(id)?.cancel();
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
      if (replacement.status == MessageStatus.succeeded) {
        _messages.sort(_compareMessagesDesc);
      }
    }
  }

  ({bool isPrivate, int? burnDuration})? _parseBurnDetail(Message message) {
    final detail = message.notificationElem?.detail?.trim();
    if (detail == null || detail.isEmpty) return null;
    try {
      final decoded = jsonDecode(detail);
      if (decoded is! Map) return null;
      final isPrivate = decoded['isPrivate'];
      if (isPrivate is! bool) return null;
      final rawDuration = decoded['burnDuration'];
      final parsedDuration = rawDuration is num
          ? rawDuration.toInt()
          : (rawDuration is String ? int.tryParse(rawDuration) : null);
      return (isPrivate: isPrivate, burnDuration: parsedDuration);
    } catch (_) {
      return null;
    }
  }

  bool _applyBurnNotificationDetail(Message message) {
    final parsed = _parseBurnDetail(message);
    if (parsed == null) return false;
    final current = privateChatState.value;
    final nextBurn = (parsed.burnDuration != null && parsed.burnDuration! > 0)
        ? parsed.burnDuration!
        : current.burnDuration;
    privateChatState.value = (
      enabled: parsed.isPrivate,
      burnDuration: nextBurn,
    );
    return true;
  }

  Future<void> _refreshPrivateChatState() async {
    final peer = userID;
    if (!_isSingleChat || peer == null || peer.isEmpty || _disposed) return;
    try {
      final info = await OpenIM.iMManager.conversationManager
          .getOneConversation(
        sourceID: peer,
        sessionType: ConversationType.single,
      );
      if (_disposed) return;
      final next = (
        enabled: info.isPrivateChat ?? false,
        burnDuration: (info.burnDuration ?? 0) > 0 ? info.burnDuration! : 30,
      );
      privateChatState.value = next;
      // Walk oldest -> newest so only messages sent inside an active
      // burn-after-reading interval (or flagged via attachedInfoElem) are
      // scheduled, matching Telegram Secret Chat semantics.
      var burnActive = false;
      var activeDuration = next.burnDuration;
      for (final msg in _messages.reversed) {
        if (msg.contentType == MessageType.burnAfterReadingNotification) {
          final parsed = _parseBurnDetail(msg);
          if (parsed != null) {
            burnActive = parsed.isPrivate;
            if (parsed.burnDuration != null && parsed.burnDuration! > 0) {
              activeDuration = parsed.burnDuration!;
            }
          }
          continue;
        }
        if (MessageFormatter.isNotification(msg)) continue;
        final isFlaggedPrivate = msg.attachedInfoElem?.isPrivateChat == true;
        final inActiveInterval = burnActive || isFlaggedPrivate;
        if (!inActiveInterval) continue;
        final isViewedIncoming = !isSelf(msg);
        if (isViewedIncoming || msg.isRead == true) {
          _scheduleBurnIfPrivate(
            msg,
            force: true,
            durationOverride: activeDuration,
          );
        }
      }
    } catch (e) {
      debugPrint('ChatController._refreshPrivateChatState failed: $e');
    }
  }

  void _applyConversationBurnState(List<ConversationInfo> list) {
    for (final c in list) {
      if (c.conversationID != conversationID) continue;
      final next = (
        enabled: c.isPrivateChat ?? false,
        burnDuration: (c.burnDuration ?? 0) > 0 ? c.burnDuration! : 30,
      );
      if (next != privateChatState.value) {
        privateChatState.value = next;
      }
      break;
    }
  }

  void _scheduleBurnIfPrivate(
    Message msg, {
    bool force = false,
    int? durationOverride,
  }) {
    if (_disposed || !_isSingleChat) return;
    if (MessageFormatter.isNotification(msg)) return;
    final state = privateChatState.value;
    if (!force && !state.enabled) return;
    final id = msg.clientMsgID;
    if (id == null || id.isEmpty || _burnDeadlinesMs.containsKey(id)) return;

    final durationSec = (msg.attachedInfoElem?.burnDuration ?? 0) > 0
        ? msg.attachedInfoElem!.burnDuration!
        : (durationOverride != null && durationOverride > 0
            ? durationOverride
            : state.burnDuration);
    final readTimeMs = msg.attachedInfoElem?.hasReadTime ?? 0;
    final baseMs = readTimeMs > 0
        ? readTimeMs
        : DateTime.now().millisecondsSinceEpoch;
    final deadlineMs = baseMs + durationSec * 1000;
    _burnDeadlinesMs[id] = deadlineMs;
    _persistBurnDeadline(msg, deadlineMs);
    _ensureBurnTicker();
    burnRemainingTick.value++;
    _safeNotify();
  }

  List<Message> _restoreOrExpireBurnDeadlines(Iterable<Message> items) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final kept = <Message>[];
    final expiredIds = <String>[];
    final expiredSeqs = <int>[];
    for (final msg in items) {
      final deadline = _readBurnDeadlineFromLocalEx(msg);
      final id = msg.clientMsgID;
      if (deadline != null && id != null && id.isNotEmpty) {
        if (deadline <= now) {
          expiredIds.add(id);
          final seq = msg.seq ?? 0;
          if (seq != 0) expiredSeqs.add(seq);
          continue;
        }
        _burnDeadlinesMs[id] = deadline;
      }
      kept.add(msg);
    }
    if (expiredIds.isNotEmpty) {
      OpenIM.iMManager.messageManager
          .deleteMessagesFromLocalStorage(
            conversationID: conversationID,
            clientMsgIDs: expiredIds,
            seqs: expiredSeqs,
          )
          .catchError((Object e) {
        debugPrint('ChatController expired burn delete failed: $e');
      });
    }
    _ensureBurnTicker();
    return kept;
  }

  int? _readBurnDeadlineFromLocalEx(Message msg) {
    final raw = msg.localEx;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final v = decoded['burnDeadlineMs'];
        if (v is num) return v.toInt();
        if (v is String) return int.tryParse(v);
      }
    } catch (_) {}
    return null;
  }

  void _persistBurnDeadline(Message msg, int deadlineMs) {
    final id = msg.clientMsgID;
    if (id == null || id.isEmpty) return;
    Map<String, dynamic> map = {};
    final raw = msg.localEx;
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) map = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    map['burnDeadlineMs'] = deadlineMs;
    final encoded = jsonEncode(map);
    msg.localEx = encoded;
    OpenIM.iMManager.messageManager
        .setMessageLocalEx(
          conversationID: conversationID,
          clientMsgID: id,
          localEx: encoded,
        )
        .catchError((Object e) {
      debugPrint('ChatController._persistBurnDeadline failed: $e');
    });
  }

  void _ensureBurnTicker() {
    if (_burnTicker != null || _burnDeadlinesMs.isEmpty || _disposed) return;
    _burnTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) {
        _burnTicker?.cancel();
        _burnTicker = null;
        return;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final expired = <String>[];
      _burnDeadlinesMs.forEach((id, deadline) {
        if (deadline <= now) expired.add(id);
      });
      final expiredIds = <String>[];
      final expiredSeqs = <int>[];
      for (final id in expired) {
        _burnDeadlinesMs.remove(id);
        _pendingBurnIncomingIds.remove(id);
        final idx = _messages.indexWhere((m) => m.clientMsgID == id);
        if (idx >= 0) {
          final target = _messages[idx];
          expiredIds.add(target.clientMsgID ?? id);
          final seq = target.seq ?? 0;
          if (seq != 0) expiredSeqs.add(seq);
        }
      }
      if (expiredIds.isNotEmpty) {
        final expiredIdSet = expiredIds.toSet();
        _messages.removeWhere(
          (m) => m.clientMsgID != null && expiredIdSet.contains(m.clientMsgID),
        );
        _safeNotify();
        OpenIM.iMManager.messageManager
            .deleteMessagesFromLocalStorage(
              conversationID: conversationID,
              clientMsgIDs: expiredIds,
              seqs: expiredSeqs,
            )
            .catchError((Object e) {
          debugPrint('ChatController burn delete failed: $e');
        });
      }
      if (_burnDeadlinesMs.isEmpty) {
        _burnTicker?.cancel();
        _burnTicker = null;
      }
      burnRemainingTick.value++;
    });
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
    _blackAddSub?.cancel();
    _blackDelSub?.cancel();
    _convChangedSub?.cancel();
    _progressSub?.cancel();
    _reconnectSub?.cancel();
    _uploadProgress.clear();
    for (final timer in _pendingFailureTimers.values) {
      timer.cancel();
    }
    _pendingFailureTimers.clear();
    _burnTicker?.cancel();
    _burnDeadlinesMs.clear();
    _pendingBurnIncomingIds.clear();
    isSending.dispose();
    scrollToBottomTick.dispose();
    incomingMessageTick.dispose();
    unreadWhileAway.dispose();
    quotingMessage.dispose();
    peerTyping.dispose();
    peerBlacklisted.dispose();
    jumpTarget.dispose();
    sendErrorNotice.dispose();
    groupMuteCheckTick.dispose();
    privateChatState.dispose();
    burnRemainingTick.dispose();
    uploadProgressTick.dispose();
    super.dispose();
  }
}
