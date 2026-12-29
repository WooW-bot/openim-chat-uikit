import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/chat_controller.dart';
import '../theme/chat_theme.dart';
import '../widgets/chat_input_bar.dart';
import '../widgets/message_bubble.dart';
import '../widgets/message_menu_overlay.dart';
import '../widgets/wechat_avatar.dart';
import '../utils/message_formatter.dart';
import 'image_viewer_page.dart';
import 'merged_messages_page.dart';

/// WeChat-style chat page powered by [ChatController].
class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.controller,
    required this.title,
    this.initialDraft,
    this.initialUnreadCount = 0,
    this.initialGroupAtType = GroupAtType.atNormal,
    this.showMessageTime = false,
    this.onPickImage,
    this.onPickImages,
    this.onTakePhoto,
    this.onPickVideo,
    this.onPickLocation,
    this.onPickFile,
    this.onPickCard,
    this.showCardAction = true,
    this.onVoiceCallTap,
    this.onVideoCallTap,
    this.onMeetingTap,
    this.onTapMeeting,
    this.onVoiceTap,
    this.onRecordStart,
    this.onRecordStop,
    this.onEmojiTap,
    this.onMoreTap,
    this.onTapVideo,
    this.onTapFile,
    this.onTapLocation,
    this.onTapCard,
    this.onTapVoice,
    this.onTapAvatar,
    this.onTapLink,
    this.onSaveImage,
    this.onMessageLongPress,
    this.customMessageBuilder,
  });

  final ChatController controller;
  final String title;
  final String? initialDraft;
  final int initialUnreadCount;
  final int initialGroupAtType;
  final bool showMessageTime;
  final Future<String?> Function()? onPickImage;
  final Future<List<String>> Function()? onPickImages;
  final Future<String?> Function()? onTakePhoto;
  final Future<
          ({
            String videoPath,
            String videoType,
            int duration,
            String snapshotPath,
          })?> Function()? onPickVideo;
  final Future<({double latitude, double longitude, String description})?>
      Function()? onPickLocation;
  final Future<({String path, String name})?> Function()? onPickFile;
  final Future<({String userID, String nickname, String? faceURL})?>
      Function()? onPickCard;
  /// Shows the built-in friend card picker in the `+` panel when [onPickCard]
  /// is not overridden.
  final bool showCardAction;
  final VoidCallback? onVoiceCallTap;
  final VoidCallback? onVideoCallTap;
  final VoidCallback? onMeetingTap;
  final ValueChanged<Message>? onTapMeeting;
  final VoidCallback? onVoiceTap;
  final Future<void> Function()? onRecordStart;
  final Future<({String path, int duration})?> Function(bool cancelled)?
      onRecordStop;
  final VoidCallback? onEmojiTap;
  final VoidCallback? onMoreTap;
  final ValueChanged<Message>? onTapVideo;
  final ValueChanged<Message>? onTapFile;
  final ValueChanged<Message>? onTapLocation;
  final ValueChanged<CardElem>? onTapCard;
  final ValueChanged<Message>? onTapVoice;
  final ValueChanged<Message>? onTapAvatar;
  final ValueChanged<String>? onTapLink;
  final Future<void> Function(ImageViewerItem item)? onSaveImage;
  final ValueChanged<Message>? onMessageLongPress;
  final Widget? Function(BuildContext context, Message message, bool isSelf)?
      customMessageBuilder;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  static const ValueKey<String> _centerKey = ValueKey<String>('chat_center');
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final List<AtUserInfo> _pendingMentions = [];
  final Set<String> _selectedMsgIds = {};
  final GlobalKey _nextAtKey = GlobalKey();
  final GlobalKey _highlightKey = GlobalKey();
  bool _selectMode = false;
  bool _mentionSheetOpen = false;
  bool _atCheckedAfterLoad = false;
  final List<({String id, bool isAtMe})> _pendingAtQueue = [];
  String? _highlightedMsgId;
  Timer? _highlightTimer;
  String? _groupMuteReason;
  Timer? _muteExpireTimer;

  String? get _currentAtLabel {
    if (_pendingAtQueue.isEmpty) return null;
    final head = _pendingAtQueue.first;
    final base = head.isAtMe ? '有人@我' : '@所有人';
    return _pendingAtQueue.length > 1
        ? '$base (${_pendingAtQueue.length})'
        : base;
  }

  @override
  void initState() {
    super.initState();
    final draft = MessageFormatter.parseDraftText(widget.initialDraft);
    widget.controller.seedDraft(widget.initialDraft);
    if (draft.isNotEmpty) {
      _inputController.value = TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      );
    }
    _inputController.addListener(_onInputChanged);
    _scrollController.addListener(_onScroll);
    widget.controller.scrollToBottomTick.addListener(_scrollToBottom);
    widget.controller.incomingMessageTick
        .addListener(_scrollToBottomIfNearEnd);
    widget.controller.jumpTarget.addListener(_handleJumpTarget);
    widget.controller.sendErrorNotice.addListener(_handleSendErrorNotice);
    widget.controller.groupMuteCheckTick.addListener(_checkGroupMuteIfNeeded);
    widget.controller.loadInitial().then((_) {
      _checkPendingAtMessage();
      _handleJumpTarget();
    });
    _checkBlacklistIfNeeded();
    _checkGroupMuteIfNeeded();
  }

  Future<void> _checkPendingAtMessage() async {
    if (!mounted || _atCheckedAfterLoad) return;
    _atCheckedAfterLoad = true;
    final isGroup =
        widget.controller.groupID != null && widget.controller.groupID!.isNotEmpty;
    if (!isGroup || widget.initialGroupAtType == GroupAtType.atNormal) return;

    final selfId = OpenIM.iMManager.userID;
    final atAllTag = OpenIM.iMManager.conversationManager.atAllTag;

    // If unread @ message is outside page 1, load up to 3 extra pages.
    var extraLoads = 0;
    while (mounted) {
      final messages = widget.controller.messages;
      if (messages.isEmpty) return;
      final scanCount = widget.initialUnreadCount > 0
          ? (widget.initialUnreadCount < messages.length
              ? widget.initialUnreadCount
              : messages.length)
          : messages.length;

      final atMeItems = <({String id, bool isAtMe})>[];
      final atAllItems = <({String id, bool isAtMe})>[];
      // messages[0] is newest; scan oldest -> newest within unread range.
      for (var i = scanCount - 1; i >= 0; i--) {
        final msg = messages[i];
        if (msg.contentType != MessageType.atText) continue;
        if (msg.sendID == selfId) continue;
        final id = msg.clientMsgID;
        if (id == null || id.isEmpty) continue;
        final atList = msg.atTextElem?.atUserList ?? const <String>[];
        if (atList.contains(selfId)) {
          atMeItems.add((id: id, isAtMe: true));
        } else if (atList.contains(atAllTag)) {
          atAllItems.add((id: id, isAtMe: false));
        }
      }

      if (atMeItems.isNotEmpty || atAllItems.isNotEmpty) {
        if (!mounted) return;
        setState(() {
          _pendingAtQueue
            ..clear()
            ..addAll(atMeItems)
            ..addAll(atAllItems);
        });
        return;
      }

      final needMore = widget.controller.hasMore &&
          extraLoads < 3 &&
          (widget.initialUnreadCount <= 0 ||
              messages.length < widget.initialUnreadCount);
      if (!needMore) return;
      extraLoads++;
      await widget.controller.loadMore();
    }
  }

  Future<void> _jumpToPendingAtMessage() async {
    if (_pendingAtQueue.isEmpty) return;
    final target = _pendingAtQueue.first;
    final currentCtx = _nextAtKey.currentContext;
    setState(() {
      _pendingAtQueue.removeAt(0);
    });
    await _scrollToMessageId(target.id, existingCtx: currentCtx);
  }

  Future<void> _scrollToMessageId(
    String targetId, {
    BuildContext? existingCtx,
  }) async {
    setState(() => _highlightedMsgId = targetId);
    _startHighlightTimer(targetId);

    if (existingCtx != null) {
      await Scrollable.ensureVisible(
        existingCtx,
        alignment: 0.4,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    final idx = widget.controller.messages
        .indexWhere((m) => m.clientMsgID == targetId);
    if (idx < 0 || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final estimated =
        (idx * 72.0).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    _scrollController.jumpTo(estimated);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _highlightedMsgId != targetId) return;
      final afterCtx = _highlightKey.currentContext;
      if (afterCtx != null) {
        Scrollable.ensureVisible(
          afterCtx,
          alignment: 0.4,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _startHighlightTimer(String msgId) {
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      setState(() {
        if (_highlightedMsgId == msgId) _highlightedMsgId = null;
      });
    });
  }

  Future<void> _handleJumpTarget() async {
    final target = widget.controller.jumpTarget.value;
    if (target == null || !mounted) return;
    widget.controller.jumpTarget.value = null;

    final targetId = target.clientMsgID ?? '';
    final targetServerId = target.serverMsgID ?? '';
    final targetSeq = target.seq ?? 0;

    String? findLoadedId() {
      for (final m in widget.controller.messages) {
        final matchClient =
            targetId.isNotEmpty && m.clientMsgID == targetId;
        final matchServer =
            targetServerId.isNotEmpty && m.serverMsgID == targetServerId;
        final matchSeq = targetSeq > 0 && m.seq == targetSeq;
        if (matchClient || matchServer || matchSeq) {
          return m.clientMsgID;
        }
      }
      return null;
    }

    var foundId = findLoadedId();
    var extraLoads = 0;
    while (foundId == null &&
        extraLoads < 5 &&
        widget.controller.hasMore &&
        mounted) {
      extraLoads++;
      await widget.controller.loadMore();
      foundId = findLoadedId();
    }

    if (!mounted) return;
    if (foundId != null && foundId.isNotEmpty) {
      await _scrollToMessageId(foundId);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('原消息较早，请继续上滑查看'),
            duration: Duration(seconds: 2),
          ),
        );
    }
  }

  Future<void> _checkBlacklistIfNeeded() async {
    final uid = widget.controller.userID;
    if (uid == null || uid.isEmpty) return;
    try {
      final list = await OpenIM.iMManager.friendshipManager.getBlacklist();
      if (!mounted) return;
      final blocked = list.any((b) => b.userID == uid);
      if (blocked != widget.controller.peerBlacklisted.value) {
        widget.controller.peerBlacklisted.value = blocked;
      }
    } catch (_) {}
  }

  void _handleSendErrorNotice() {
    final msg = widget.controller.sendErrorNotice.value;
    if (msg == null || !mounted) return;
    widget.controller.sendErrorNotice.value = null;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(milliseconds: 2500),
        ),
      );
  }

  Future<void> _checkGroupMuteIfNeeded() async {
    final gid = widget.controller.groupID;
    if (gid == null || gid.isEmpty) return;
    final selfId = OpenIM.iMManager.userID;
    try {
      final results = await Future.wait([
        OpenIM.iMManager.groupManager.getGroupsInfo(groupIDList: [gid]),
        OpenIM.iMManager.groupManager.getGroupMembersInfo(
          groupID: gid,
          userIDList: [selfId],
        ),
      ]);
      if (!mounted) return;
      final groupInfo = (results[0] as List<GroupInfo>).firstOrNull;
      final selfMember = (results[1] as List<GroupMembersInfo>).firstOrNull;
      final now = DateTime.now().millisecondsSinceEpoch;
      final muteEnd = selfMember?.muteEndTime ?? 0;
      final roleLevel = selfMember?.roleLevel ?? 20;
      final isAdminOrOwner = roleLevel == 100 || roleLevel == 60;

      _muteExpireTimer?.cancel();
      String? reason;
      if (muteEnd > now) {
        reason = '你已被禁言';
        final remainMs = muteEnd - now;
        if (remainMs < const Duration(hours: 24).inMilliseconds) {
          _muteExpireTimer = Timer(
            Duration(milliseconds: remainMs + 500),
            _checkGroupMuteIfNeeded,
          );
        }
      } else if (groupInfo?.status == GroupStatus.muted && !isAdminOrOwner) {
        reason = '全员禁言中';
      }

      if (reason != _groupMuteReason) {
        setState(() => _groupMuteReason = reason);
      }
    } catch (e) {
      debugPrint('ChatPage._checkGroupMuteIfNeeded failed: $e');
    }
  }

  void _onInputChanged() {
    if (_inputController.text.isNotEmpty) {
      widget.controller.reportTyping();
    }
  }

  void _scrollToBottom() {
    widget.controller.isNearBottom = true;
    widget.controller.markAllReadAndClearPending();
    if (!_scrollController.hasClients) return;
    final target = _scrollController.position.minScrollExtent;
    _scrollController
        .animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    )
        .whenComplete(() {
      if (!mounted) return;
      if (_scrollController.hasClients &&
          _scrollController.position.pixels <=
              _scrollController.position.minScrollExtent + 2) {
        widget.controller.resetScrollAnchor();
      }
    });
  }

  void _scrollToBottomIfNearEnd() {
    if (!_scrollController.hasClients) return;
    // Only auto-scroll if the user is already near the latest message.
    final pos = _scrollController.position;
    if (pos.pixels - pos.minScrollExtent < 180) {
      _scrollToBottom();
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final nearBottom = (pos.pixels - pos.minScrollExtent) < 180;
    widget.controller.isNearBottom = nearBottom;
    if (nearBottom) {
      widget.controller.markAllReadAndClearPending();
      if (widget.controller.pendingNewOffset > 0 &&
          pos.pixels <= pos.minScrollExtent + 2) {
        widget.controller.resetScrollAnchor();
      }
    }
    if (pos.pixels >= pos.maxScrollExtent - 160) {
      widget.controller.loadMore();
    }
  }

  VoidCallback? _dismissMenuFn;

  void _dismissMenu() {
    final fn = _dismissMenuFn;
    _dismissMenuFn = null;
    fn?.call();
  }

  @override
  void dispose() {
    _dismissMenu();
    _highlightTimer?.cancel();
    _muteExpireTimer?.cancel();
    _inputController.removeListener(_onInputChanged);
    widget.controller.saveDraft(_inputController.text);
    widget.controller.scrollToBottomTick.removeListener(_scrollToBottom);
    widget.controller.incomingMessageTick
        .removeListener(_scrollToBottomIfNearEnd);
    widget.controller.jumpTarget.removeListener(_handleJumpTarget);
    widget.controller.sendErrorNotice.removeListener(_handleSendErrorNotice);
    widget.controller.groupMuteCheckTick
        .removeListener(_checkGroupMuteIfNeeded);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _inputController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: ListenableBuilder(
          listenable: widget.controller,
          builder: (_, __) => ValueListenableBuilder<bool>(
            valueListenable: widget.controller.peerTyping,
            builder: (_, typing, __) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.controller.isLoading && !_selectMode) ...[
                  const CupertinoActivityIndicator(radius: 7),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    _selectMode
                        ? '已选 ${_selectedMsgIds.length} 条'
                        : (typing ? '对方正在输入...' : widget.title),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: _selectMode
            ? [
                TextButton(
                  onPressed: _exitSelectMode,
                  child: Text(
                    '取消',
                    style: TextStyle(color: theme.primaryTextColor),
                  ),
                ),
              ]
            : [
                if (widget.onVideoCallTap != null ||
                    widget.onVoiceCallTap != null)
                  IconButton(
                    tooltip: '音视频通话',
                    onPressed: () {
                      if (widget.onVideoCallTap != null &&
                          widget.onVoiceCallTap != null) {
                        _showCallActionSheet(context, theme);
                      } else if (widget.onVideoCallTap != null) {
                        widget.onVideoCallTap?.call();
                      } else {
                        widget.onVoiceCallTap?.call();
                      }
                    },
                    icon: Icon(
                      Icons.phone_outlined,
                      color: theme.primaryTextColor,
                      size: 22,
                    ),
                  ),
                IconButton(
                  onPressed: widget.onMoreTap,
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    color: theme.primaryTextColor,
                  ),
                ),
              ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: ColoredBox(
            color: theme.dividerColor,
            child: const SizedBox(height: 0.5, width: double.infinity),
          ),
        ),
      ),
      body: Column(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: widget.controller.peerBlacklisted,
            builder: (context, blocked, _) {
              if (!blocked) return const SizedBox.shrink();
              return Container(
                width: double.infinity,
                color: theme.dangerColor.withValues(alpha: 0.1),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Text(
                  '对方已在你的黑名单中，可能无法接收消息',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.dangerColor, fontSize: 12),
                ),
              );
            },
          ),
          ValueListenableBuilder<({bool enabled, int burnDuration})>(
            valueListenable: widget.controller.privateChatState,
            builder: (context, burn, _) {
              if (!burn.enabled) return const SizedBox.shrink();
              final sec = burn.burnDuration;
              final label = sec % 86400 == 0
                  ? '${sec ~/ 86400} 天'
                  : sec % 3600 == 0
                      ? '${sec ~/ 3600} 小时'
                      : sec % 60 == 0
                          ? '${sec ~/ 60} 分钟'
                          : '$sec 秒';
              return Container(
                width: double.infinity,
                color: const Color(0xFFFA9D3B).withValues(alpha: 0.12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.local_fire_department_rounded,
                      size: 14,
                      color: Color(0xFFFA9D3B),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '已开启阅后即焚 · 消息已读 $label 后销毁',
                      style: const TextStyle(
                        color: Color(0xFFD47B14),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          Expanded(
            child: Stack(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => FocusScope.of(context).unfocus(),
                  child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final messages = widget.controller.messages;

                final isGroup = widget.controller.groupID != null &&
                    widget.controller.groupID!.isNotEmpty;
                final split = widget.controller.pendingNewOffset
                    .clamp(0, messages.length);

                Widget buildMessageItem(int msgIndex) {
                  final msg = messages[msgIndex];
                  final isSelf = widget.controller.isSelf(msg);
                  final showTime = _shouldShowTime(messages, msgIndex);
                  final reEdit = widget.controller.revokedEntryFor(msg);
                  final msgId = msg.clientMsgID;
                  final isSelectable = _selectMode &&
                      msgId != null &&
                      msgId.isNotEmpty &&
                      !MessageFormatter.isNotification(msg);
                  final isSelected =
                      isSelectable && _selectedMsgIds.contains(msgId);
                  final quoted = msg.quoteElem?.quoteMessage;
                  final quoteClientId = quoted?.clientMsgID ?? '';
                  final quoteServerId = quoted?.serverMsgID ?? '';
                  final quoteSeq = quoted?.seq ?? 0;
                  final hasQuoteRef = quoteClientId.isNotEmpty ||
                      quoteServerId.isNotEmpty ||
                      quoteSeq > 0;
                  final targetQuoteMsg = hasQuoteRef
                      ? messages.where((m) {
                          if (quoteClientId.isNotEmpty &&
                              m.clientMsgID == quoteClientId) {
                            return true;
                          }
                          if (quoteServerId.isNotEmpty &&
                              m.serverMsgID == quoteServerId) {
                            return true;
                          }
                          if (quoteSeq > 0 && m.seq == quoteSeq) {
                            return true;
                          }
                          return false;
                        }).firstOrNull
                      : null;
                  final quoteRevoked = targetQuoteMsg?.contentType ==
                      MessageType.revokeMessageNotification;
                  final quoteTargetId = targetQuoteMsg?.clientMsgID;
                  final isUploadingPic =
                      (msg.contentType == MessageType.picture ||
                              msg.contentType == MessageType.video) &&
                          msg.status == MessageStatus.sending;
                  Widget buildBubble(int? progress) => MessageBubble(
                        message: msg,
                        isSelf: isSelf,
                        isHighlighted:
                            msgId != null && msgId == _highlightedMsgId,
                        uploadProgress: progress,
                        quoteRevoked: quoteRevoked,
                        onTapQuote: (quoteTargetId != null &&
                                quoteTargetId.isNotEmpty &&
                                !quoteRevoked)
                        ? () => _scrollToMessageId(quoteTargetId)
                        : null,
                    showSenderName: isGroup && !isSelf,
                    showReadStatus: !isGroup && isSelf,
                    showMessageTime: widget.showMessageTime,
                    customMessageBuilder: widget.customMessageBuilder,
                    onTapAvatar: widget.onTapAvatar != null
                        ? () => widget.onTapAvatar!(msg)
                        : null,
                    onTapLink: widget.onTapLink,
                    onTap: _selectMode
                        ? (isSelectable ? () => _toggleSelected(msgId) : null)
                        : () => _handleMessageTap(context, msg),
                    onRetry: () => widget.controller.retrySend(msg),
                    onReEdit: (!_selectMode && reEdit != null)
                        ? () {
                            _pendingMentions
                              ..clear()
                              ..addAll(reEdit.atUsers);
                            widget.controller.setQuoteMessage(
                              reEdit.quoteMessage,
                            );
                            _inputController.value = TextEditingValue(
                              text: reEdit.text,
                              selection: TextSelection.collapsed(
                                offset: reEdit.text.length,
                              ),
                            );
                            _inputFocusNode.requestFocus();
                          }
                        : null,
                    onLongPressWithRect: _selectMode
                        ? null
                        : (rect) {
                            if (widget.onMessageLongPress != null) {
                              widget.onMessageLongPress!(msg);
                            } else {
                              _showDefaultActions(context, msg, isSelf, rect);
                            }
                          },
                  );
                  final bubble = isUploadingPic
                      ? ValueListenableBuilder<int>(
                          valueListenable:
                              widget.controller.uploadProgressTick,
                          builder: (_, __, ___) => buildBubble(
                            widget.controller.uploadProgressOf(msg),
                          ),
                        )
                      : buildBubble(null);

                  final row = isSelectable
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _toggleSelected(msgId),
                          child: Row(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: Icon(
                                  isSelected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  color: isSelected
                                      ? theme.primaryColor
                                      : theme.secondaryTextColor,
                                  size: 22,
                                ),
                              ),
                              Expanded(
                                child: IgnorePointer(child: bubble),
                              ),
                            ],
                          ),
                        )
                      : bubble;

                  Widget anchoredRow = row;
                  if (!MessageFormatter.isNotification(msg) &&
                      widget.controller.remainingBurnSeconds(msg) != null) {
                    anchoredRow = ValueListenableBuilder<int>(
                      valueListenable: widget.controller.burnRemainingTick,
                      builder: (context, _, __) {
                        final remain =
                            widget.controller.remainingBurnSeconds(msg);
                        if (remain == null) return row;
                        final self = widget.controller.isSelf(msg);
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: self
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: [
                            row,
                            Padding(
                              padding: EdgeInsets.only(
                                left: self ? 0 : 64,
                                right: self ? 64 : 0,
                                bottom: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.local_fire_department_rounded,
                                    size: 12,
                                    color: Color(0xFFFA9D3B),
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    '${remain}s 后销毁',
                                    style: const TextStyle(
                                      color: Color(0xFFD47B14),
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  }
                  if (msgId != null && msgId == _highlightedMsgId) {
                    anchoredRow =
                        KeyedSubtree(key: _highlightKey, child: anchoredRow);
                  }
                  if (msgId != null &&
                      _pendingAtQueue.isNotEmpty &&
                      msgId == _pendingAtQueue.first.id) {
                    anchoredRow =
                        KeyedSubtree(key: _nextAtKey, child: anchoredRow);
                  }

                  final Widget item = !showTime
                      ? anchoredRow
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 12, bottom: 4),
                              child: Text(
                                MessageFormatter.formatTime(
                                  msg.sendTime,
                                  showTimeForOlder: true,
                                ),
                                style: TextStyle(
                                  color: theme.secondaryTextColor,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            anchoredRow,
                          ],
                        );
                  return (msgId != null && msgId.isNotEmpty)
                      ? KeyedSubtree(
                          key: ValueKey<String>(msgId),
                          child: item,
                        )
                      : item;
                }

                final olderCount = messages.length -
                    split +
                    (widget.controller.isLoadingMore ? 1 : 0);

                return CustomScrollView(
                  controller: _scrollController,
                  reverse: true,
                  center: _centerKey,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.only(bottom: 8),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) => buildMessageItem(split - 1 - index),
                          childCount: split,
                          findChildIndexCallback: (key) {
                            if (key is! ValueKey<String>) return null;
                            final msgIdx = messages
                                .indexWhere((m) => m.clientMsgID == key.value);
                            if (msgIdx < 0 || msgIdx >= split) return null;
                            return split - 1 - msgIdx;
                          },
                        ),
                      ),
                    ),
                    SliverPadding(
                      key: _centerKey,
                      padding: const EdgeInsets.only(top: 8),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final msgIndex = split + index;
                            if (msgIndex >= messages.length) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Center(
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ),
                              );
                            }
                            return buildMessageItem(msgIndex);
                          },
                          findChildIndexCallback: (key) {
                            if (key is! ValueKey<String>) return null;
                            final msgIdx = messages
                                .indexWhere((m) => m.clientMsgID == key.value);
                            if (msgIdx < split) return null;
                            return msgIdx - split;
                          },
                          childCount: olderCount,
                        ),
                      ),
                    ),
                  ],
                );
              },
              ),
            ),
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_currentAtLabel != null) ...[
                        Material(
                          color: theme.surfaceColor,
                          elevation: 2,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: _jumpToPendingAtMessage,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.arrow_upward_rounded,
                                    size: 14,
                                    color: _pendingAtQueue.first.isAtMe
                                        ? theme.dangerColor
                                        : theme.primaryColor,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _currentAtLabel!,
                                    style: TextStyle(
                                      color: _pendingAtQueue.first.isAtMe
                                          ? theme.dangerColor
                                          : theme.primaryColor,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      ValueListenableBuilder<int>(
                        valueListenable: widget.controller.unreadWhileAway,
                        builder: (context, count, _) {
                          if (count <= 0) return const SizedBox.shrink();
                          return Material(
                            color: theme.surfaceColor,
                            elevation: 2,
                            borderRadius: BorderRadius.circular(18),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: _scrollToBottom,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.arrow_downward_rounded,
                                      size: 14,
                                      color: theme.primaryColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '$count 条新消息',
                                      style: TextStyle(
                                        color: theme.primaryColor,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_selectMode)
            _buildSelectActionBar(theme)
          else if (_groupMuteReason != null)
            ColoredBox(
              color: theme.inputBarBackground,
              child: Container(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: theme.dividerColor, width: 0.5),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: SizedBox(
                    height: 52,
                    child: Center(
                      child: Text(
                        _groupMuteReason!,
                        style: TextStyle(
                          color: theme.secondaryTextColor,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            ValueListenableBuilder<bool>(
              valueListenable: widget.controller.isSending,
              builder: (context, isSending, _) {
                return ValueListenableBuilder<Message?>(
                  valueListenable: widget.controller.quotingMessage,
                  builder: (context, quoting, _) {
                    final quoteLabel = quoting != null
                        ? '${quoting.senderNickname?.trim().isNotEmpty == true ? '${quoting.senderNickname}：' : ''}${MessageFormatter.bubbleText(quoting)}'
                        : null;
                    return ChatInputBar(
                      controller: _inputController,
                      focusNode: _inputFocusNode,
                      isSending: isSending,
                      onSend: _handleSendText,
                      onPickImage: widget.onPickImages != null
                          ? _pickAndSendImages
                          : (widget.onPickImage != null
                              ? () => _pickAndSendImage(widget.onPickImage!)
                              : null),
                      onTakePhoto: widget.onTakePhoto != null
                          ? () => _pickAndSendImage(widget.onTakePhoto!)
                          : null,
                      onPickVideo: widget.onPickVideo != null
                          ? _pickAndSendVideo
                          : null,
                      onPickLocation: widget.onPickLocation != null
                          ? _pickAndSendLocation
                          : null,
                      onPickFile:
                          widget.onPickFile != null ? _pickAndSendFile : null,
                      onPickCard: (widget.onPickCard != null ||
                              widget.showCardAction)
                          ? _pickAndSendCard
                          : null,
                      onVoiceCallTap: widget.onVoiceCallTap,
                      onVideoCallTap: widget.onVideoCallTap,
                      onMeetingTap: widget.onMeetingTap,
                      onVoiceTap: widget.onVoiceTap,
                      onRecordStart: widget.onRecordStart != null
                          ? () => widget.onRecordStart!()
                          : null,
                      onRecordStop: widget.onRecordStop != null
                          ? (cancelled) async {
                              final res = await widget.onRecordStop!(cancelled);
                              if (!cancelled && res != null) {
                                await widget.controller.sendVoice(
                                  soundPath: res.path,
                                  duration: res.duration,
                                );
                              }
                            }
                          : null,
                      onEmojiTap: widget.onEmojiTap,
                      onAtTyped: _isGroupChat ? _openMentionPicker : null,
                      quotingText: quoteLabel,
                      onCancelQuote: widget.controller.clearQuoteMessage,
                      onTextTooLong: () {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            const SnackBar(
                              content: Text('消息内容过长，请分段发送'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                      },
                    );
                  },
                );
              },
            ),
        ],
      ),
    );
  }

  static bool _shouldShowTime(List<Message> messages, int index) {
    final current = messages[index].sendTime ?? 0;
    if (current <= 0) return false;
    // messages is newest-first: index + 1 is the previous chronological message.
    if (index == messages.length - 1) return true;
    final prev = messages[index + 1].sendTime ?? 0;
    return (current - prev).abs() > 5 * 60 * 1000;
  }

  bool get _isGroupChat =>
      widget.controller.groupID != null &&
      widget.controller.groupID!.isNotEmpty;

  Future<void> _handleSendText(String rawText) async {
    if (!_isGroupChat || _pendingMentions.isEmpty) {
      await widget.controller.sendText(rawText);
      return;
    }

    var text = rawText;
    final usedIds = <String>[];
    final usedInfos = <AtUserInfo>[];
    final sortedMentions = List<AtUserInfo>.from(_pendingMentions)
      ..sort((a, b) =>
          (b.groupNickname?.length ?? 0).compareTo(a.groupNickname?.length ?? 0));
    for (final info in sortedMentions) {
      final uid = info.atUserID;
      final nick = info.groupNickname;
      if (uid == null || uid.isEmpty || nick == null || nick.isEmpty) continue;
      final displayToken = uid == OpenIM.iMManager.conversationManager.atAllTag
          ? '@所有人'
          : '@$nick';
      if (text.contains(displayToken)) {
        text = text.replaceAll(displayToken, '@$uid');
        if (!usedIds.contains(uid)) {
          usedIds.add(uid);
          usedInfos.add(info);
        }
      }
    }
    _pendingMentions.clear();

    if (usedIds.isEmpty) {
      await widget.controller.sendText(rawText);
    } else {
      await widget.controller.sendAtText(
        text,
        atUserIDList: usedIds,
        atUserInfoList: usedInfos,
      );
    }
  }

  Future<void> _openMentionPicker() async {
    final gid = widget.controller.groupID;
    if (gid == null || gid.isEmpty || _mentionSheetOpen) return;
    _mentionSheetOpen = true;

    try {
      final members = await OpenIM.iMManager.groupManager.getGroupMemberList(
        groupID: gid,
        count: 100,
      );
      if (!mounted) return;
      final allTag = OpenIM.iMManager.conversationManager.atAllTag;
      final picked = await showModalBottomSheet<AtUserInfo>(
        context: context,
        builder: (sheetContext) {
          final theme = ChatThemeData.of(sheetContext);
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: theme.primaryColor,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const Icon(Icons.group, color: Colors.white, size: 20),
                  ),
                  title: const Text('所有人'),
                  onTap: () => Navigator.pop(
                    sheetContext,
                    AtUserInfo(atUserID: allTag, groupNickname: '所有人'),
                  ),
                ),
                for (final m in members)
                  if (m.userID != widget.controller.selfUserID)
                    ListTile(
                      leading: WeChatAvatar(
                        url: m.faceURL,
                        name: m.nickname ?? m.userID,
                        size: 36,
                        radius: 5,
                      ),
                      title: Text(
                        m.nickname?.trim().isNotEmpty == true
                            ? m.nickname!
                            : (m.userID ?? ''),
                      ),
                      onTap: () => Navigator.pop(
                        sheetContext,
                        AtUserInfo(
                          atUserID: m.userID,
                          groupNickname: m.nickname?.trim().isNotEmpty == true
                              ? m.nickname!
                              : (m.userID ?? ''),
                        ),
                      ),
                    ),
              ],
            ),
          );
        },
      );

      if (picked != null && picked.groupNickname != null) {
        _pendingMentions.add(picked);
        final current = _inputController.text;
        final suffix = '${picked.groupNickname} ';
        final next = current.endsWith('@')
            ? '$current$suffix'
            : '$current@$suffix';
        _inputController.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
      }
    } finally {
      _mentionSheetOpen = false;
    }
  }

  Future<void> _pickAndSendImage(Future<String?> Function() picker) async {
    final path = await picker();
    if (path != null && path.isNotEmpty) {
      await widget.controller.sendImage(path);
    }
  }

  Future<void> _pickAndSendImages() async {
    final paths = await widget.onPickImages!();
    if (paths.isNotEmpty) {
      await widget.controller.sendImages(paths);
    }
  }

  Future<void> _pickAndSendLocation() async {
    final loc = await widget.onPickLocation!();
    if (loc != null) {
      await widget.controller.sendLocation(
        latitude: loc.latitude,
        longitude: loc.longitude,
        description: loc.description,
      );
    }
  }

  Future<void> _pickAndSendFile() async {
    final file = await widget.onPickFile!();
    if (file != null && file.path.isNotEmpty && file.name.isNotEmpty) {
      await widget.controller.sendFile(
        filePath: file.path,
        fileName: file.name,
      );
    }
  }

  Future<void> _pickAndSendVideo() async {
    final video = await widget.onPickVideo!();
    if (video != null &&
        video.videoPath.isNotEmpty &&
        video.snapshotPath.isNotEmpty) {
      await widget.controller.sendVideo(
        videoPath: video.videoPath,
        videoType: video.videoType,
        duration: video.duration,
        snapshotPath: video.snapshotPath,
      );
    }
  }

  Future<void> _pickAndSendCard() async {
    if (widget.onPickCard != null) {
      final card = await widget.onPickCard!();
      if (card != null && card.userID.isNotEmpty) {
        await widget.controller.sendCard(
          userID: card.userID,
          nickname: card.nickname,
          faceURL: card.faceURL,
        );
      }
      return;
    }

    final friends = await OpenIM.iMManager.friendshipManager.getFriendList();
    if (!mounted) return;
    final picked = await showModalBottomSheet<FriendInfo>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: friends.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('暂无好友可发送名片', textAlign: TextAlign.center),
              )
            : ListView.builder(
                shrinkWrap: true,
                itemCount: friends.length,
                itemBuilder: (_, i) {
                  final f = friends[i];
                  final name = f.remark?.trim().isNotEmpty == true
                      ? f.remark!
                      : (f.nickname?.trim().isNotEmpty == true
                          ? f.nickname!
                          : (f.userID ?? ''));
                  return ListTile(
                    leading: WeChatAvatar(
                      url: f.faceURL,
                      name: name,
                      size: 36,
                      radius: 5,
                    ),
                    title: Text(name),
                    onTap: () => Navigator.pop(sheetCtx, f),
                  );
                },
              ),
      ),
    );
    if (picked != null && picked.userID?.isNotEmpty == true) {
      final name = picked.nickname?.trim().isNotEmpty == true
          ? picked.nickname!
          : (picked.remark?.trim().isNotEmpty == true
              ? picked.remark!
              : picked.userID!);
      await widget.controller.sendCard(
        userID: picked.userID!,
        nickname: name,
        faceURL: picked.faceURL,
      );
    }
  }

  void _enterSelectMode(Message initial) {
    final id = initial.clientMsgID;
    setState(() {
      _selectMode = true;
      _selectedMsgIds.clear();
      if (id != null && id.isNotEmpty) _selectedMsgIds.add(id);
    });
  }

  void _exitSelectMode() {
    setState(() {
      _selectMode = false;
      _selectedMsgIds.clear();
    });
  }

  void _toggleSelected(String id) {
    setState(() {
      if (!_selectedMsgIds.add(id)) {
        _selectedMsgIds.remove(id);
      }
    });
  }

  Widget _buildSelectActionBar(ChatThemeData theme) {
    final hasSelection = _selectedMsgIds.isNotEmpty;
    return ColoredBox(
      color: theme.inputBarBackground,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: theme.dividerColor, width: 0.5),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 52,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                TextButton.icon(
                  onPressed: hasSelection ? _mergeForwardSelected : null,
                  icon: const Icon(Icons.forward_to_inbox_outlined, size: 20),
                  label: const Text('合并转发'),
                ),
                TextButton.icon(
                  onPressed: hasSelection ? _deleteSelected : null,
                  icon: Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: hasSelection ? theme.dangerColor : null,
                  ),
                  label: Text(
                    '删除',
                    style: TextStyle(
                      color: hasSelection ? theme.dangerColor : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<ConversationInfo?> _pickForwardTarget() async {
    final theme = ChatThemeData.of(context);
    return showModalBottomSheet<ConversationInfo>(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (_) => const _ForwardTargetSheet(),
    );
  }

  Future<void> _mergeForwardSelected() async {
    final allSelected = widget.controller.messages
        .where((m) =>
            m.clientMsgID != null && _selectedMsgIds.contains(m.clientMsgID))
        .toList();
    final selected = allSelected
        .where((m) =>
            m.status == MessageStatus.succeeded &&
            m.contentType != MessageType.revokeMessageNotification)
        .toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('请选择已发送成功的消息进行合并转发'),
            duration: Duration(seconds: 2),
          ),
        );
      return;
    }
    final skippedCount = allSelected.length - selected.length;

    final target = await _pickForwardTarget();
    if (target == null) return;

    final selfName = OpenIM.iMManager.userInfo.nickname?.trim() ?? '';
    final title = _isGroupChat
        ? '群聊的聊天记录'
        : (selfName.isNotEmpty
            ? '$selfName和${widget.title}的聊天记录'
            : '${widget.title}的聊天记录');
    try {
      await widget.controller.sendMerger(
        messageList: selected,
        title: title,
        targetUserID: target.userID?.isNotEmpty == true ? target.userID : null,
        targetGroupID:
            target.groupID?.isNotEmpty == true ? target.groupID : null,
      );
      if (!mounted) return;
      _exitSelectMode();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              skippedCount > 0
                  ? '已发送合并转发（已跳过 $skippedCount 条不可转发消息）'
                  : '已发送合并转发',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('发送失败: $e')));
    }
  }

  Future<void> _forwardSingleMessage(Message msg) async {
    final target = await _pickForwardTarget();
    if (target == null) return;
    try {
      await widget.controller.sendForward(
        message: msg,
        targetUserID: target.userID?.isNotEmpty == true ? target.userID : null,
        targetGroupID:
            target.groupID?.isNotEmpty == true ? target.groupID : null,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('已转发'),
            duration: Duration(seconds: 2),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('转发失败: $e')));
    }
  }

  Future<void> _deleteSelected() async {
    final selected = widget.controller.messages
        .where((m) =>
            m.clientMsgID != null && _selectedMsgIds.contains(m.clientMsgID))
        .toList();
    for (final msg in selected) {
      await widget.controller.deleteMessage(msg);
    }
    if (!mounted) return;
    _exitSelectMode();
  }

  void _handleMessageTap(BuildContext context, Message msg) {
    switch (msg.contentType) {
      case MessageType.picture:
        // Build chronological gallery from all loaded picture messages.
        final picMessages = widget.controller.messages.reversed
            .where((m) => m.contentType == MessageType.picture)
            .toList();
        final items = picMessages.map((m) {
          final url = m.pictureElem?.sourcePicture?.url ??
              m.pictureElem?.snapshotPicture?.url ??
              '';
          return ImageViewerItem(
            url: url,
            thumbnailUrl: m.pictureElem?.snapshotPicture?.url,
            localPath: m.pictureElem?.sourcePath,
            heroTag: m.clientMsgID,
          );
        }).toList();
        final idx = picMessages
            .indexWhere((m) => m.clientMsgID == msg.clientMsgID);
        if (items.isNotEmpty) {
          ImageViewerPage.openGallery(
            context,
            items: items,
            initialIndex: idx >= 0 ? idx : 0,
            onSaveImage: widget.onSaveImage != null
                ? (item) => widget.onSaveImage!(item)
                : null,
          );
        }
      case MessageType.merger:
        final elem = msg.mergeElem;
        if (elem != null) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => MergedMessagesPage(
                mergeElem: elem,
                onSaveImage: widget.onSaveImage,
                onTapVideo: widget.onTapVideo,
              ),
            ),
          );
        }
      case MessageType.card:
        final card = msg.cardElem;
        if (card != null) widget.onTapCard?.call(card);
      case MessageType.voice:
        widget.onTapVoice?.call(msg);
      case MessageType.video:
        widget.onTapVideo?.call(msg);
      case MessageType.file:
        widget.onTapFile?.call(msg);
      case MessageType.location:
        widget.onTapLocation?.call(msg);
      case MessageType.custom:
        if (MessageFormatter.parseMeetingMessage(msg) != null) {
          widget.onTapMeeting?.call(msg);
        }
    }
  }

  void _showCallActionSheet(BuildContext context, ChatThemeData theme) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: theme.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.videocam_outlined,
                color: theme.primaryTextColor,
              ),
              title: Text(
                '视频通话',
                style: TextStyle(color: theme.primaryTextColor, fontSize: 16),
              ),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                widget.onVideoCallTap?.call();
              },
            ),
            Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
            ListTile(
              leading: Icon(
                Icons.call_outlined,
                color: theme.primaryTextColor,
              ),
              title: Text(
                '语音通话',
                style: TextStyle(color: theme.primaryTextColor, fontSize: 16),
              ),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                widget.onVoiceCallTap?.call();
              },
            ),
            Container(height: 8, color: theme.pageBackground),
            ListTile(
              title: Text(
                '取消',
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.primaryTextColor, fontSize: 16),
              ),
              onTap: () => Navigator.of(sheetCtx).pop(),
            ),
          ],
        ),
      ),
    );
  }

  void _showDefaultActions(
    BuildContext context,
    Message msg,
    bool isSelf,
    Rect anchorRect,
  ) {
    HapticFeedback.lightImpact();
    _dismissMenu();

    final copyText = switch (msg.contentType) {
      MessageType.text => msg.textElem?.content,
      MessageType.atText => MessageFormatter.formatAtText(msg),
      MessageType.quote => msg.quoteElem?.text,
      _ => null,
    };
    final sendTime = msg.sendTime ?? 0;
    final revokeWindowMs = msg.contentType == MessageType.file
        ? const Duration(hours: 3).inMilliseconds
        : const Duration(minutes: 2).inMilliseconds;
    final withinRevokeWindow = sendTime <= 0 ||
        (DateTime.now().millisecondsSinceEpoch - sendTime) <= revokeWindowMs;
    final isRevoked = msg.contentType == MessageType.revokeMessageNotification;
    final canRevoke = isSelf && !isRevoked && withinRevokeWindow;

    final actions = <MessageMenuAction>[
      if (copyText != null && copyText.isNotEmpty)
        MessageMenuAction(
          icon: Icons.copy_outlined,
          label: '复制',
          onTap: () => Clipboard.setData(ClipboardData(text: copyText)),
        ),
      if (!isRevoked && msg.status == MessageStatus.succeeded)
        MessageMenuAction(
          icon: Icons.shortcut_outlined,
          label: '转发',
          onTap: () => _forwardSingleMessage(msg),
        ),
      MessageMenuAction(
        icon: Icons.delete_outline,
        label: '删除',
        onTap: () => widget.controller.deleteMessage(msg),
      ),
      if (!isRevoked)
        MessageMenuAction(
          icon: Icons.checklist_outlined,
          label: '多选',
          onTap: () => _enterSelectMode(msg),
        ),
      if (!isRevoked)
        MessageMenuAction(
          icon: Icons.format_quote_outlined,
          label: '引用',
          onTap: () => widget.controller.setQuoteMessage(msg),
        ),
      if (canRevoke)
        MessageMenuAction(
          icon: Icons.undo_outlined,
          label: '撤回',
          onTap: () => widget.controller.revokeMessage(msg),
        ),
    ];

    _dismissMenuFn = showWeChatMessageMenu(
      context: context,
      anchorRect: anchorRect,
      actions: actions,
      isSelf: isSelf,
      onDismiss: () => _dismissMenuFn = null,
    );
  }
}

/// Paginated, searchable WeChat-style conversation picker used for forwarding.
class _ForwardTargetSheet extends StatefulWidget {
  const _ForwardTargetSheet();

  @override
  State<_ForwardTargetSheet> createState() => _ForwardTargetSheetState();
}

class _ForwardTargetSheetState extends State<_ForwardTargetSheet> {
  static const int _pageSize = 50;

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<ConversationInfo> _conversations = <ConversationInfo>[];

  bool _loading = false;
  bool _hasMore = true;
  int _rawOffset = 0;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadMore();
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 120) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() => _loading = true);
    try {
      final page = await OpenIM.iMManager.conversationManager
          .getConversationListSplit(
        offset: _rawOffset,
        count: _pageSize,
      );
      if (!mounted) return;
      _rawOffset += page.length;
      setState(() {
        final seen = _conversations.map((c) => c.conversationID).toSet();
        for (final c in page) {
          if (seen.add(c.conversationID)) {
            _conversations.add(c);
          }
        }
        _hasMore = page.length >= _pageSize;
        _loading = false;
      });
      if (_query.trim().isNotEmpty && _filtered.isEmpty && _hasMore) {
        await _loadMore();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  List<ConversationInfo> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _conversations;
    return _conversations.where((c) {
      final name = (c.showName ?? '').toLowerCase();
      final id = c.conversationID.toLowerCase();
      return name.contains(q) || id.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final items = _filtered;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;

    final screenH = MediaQuery.sizeOf(context).height;
    final availableH = (screenH - viewInsetsBottom).clamp(220.0, screenH);

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: availableH * 0.78,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  '选择会话',
                  style: TextStyle(
                    color: theme.secondaryTextColor,
                    fontSize: 13,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) {
                    setState(() => _query = v);
                    if (v.trim().isNotEmpty && _filtered.isEmpty && _hasMore) {
                      _loadMore();
                    }
                  },
                  style: TextStyle(
                    color: theme.primaryTextColor,
                    fontSize: 14,
                  ),
                  decoration: InputDecoration(
                    hintText: '搜索会话',
                    hintStyle: TextStyle(
                      color: theme.hintTextColor,
                      fontSize: 14,
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      size: 18,
                      color: theme.hintTextColor,
                    ),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.close,
                              size: 16,
                              color: theme.hintTextColor,
                            ),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: theme.pageBackground,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
              Flexible(
                child: items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: _loading
                            ? SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: theme.hintTextColor,
                                ),
                              )
                            : Text(
                                _query.trim().isNotEmpty
                                    ? '未找到匹配会话'
                                    : '暂无会话',
                                style: TextStyle(
                                  color: theme.hintTextColor,
                                  fontSize: 14,
                                ),
                              ),
                      )
                    : ListView.separated(
                        controller: _scrollCtrl,
                        shrinkWrap: true,
                        itemCount: items.length + (_loading ? 1 : 0),
                        separatorBuilder: (_, __) => Divider(
                          height: 0.5,
                          thickness: 0.5,
                          indent: 64,
                          color: theme.dividerColor,
                        ),
                        itemBuilder: (_, i) {
                          if (i >= items.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: theme.hintTextColor,
                                  ),
                                ),
                              ),
                            );
                          }
                          final c = items[i];
                          final name = c.showName?.trim().isNotEmpty == true
                              ? c.showName!
                              : c.conversationID;
                          return ListTile(
                            leading: WeChatAvatar(
                              url: c.faceURL,
                              name: name,
                              size: 36,
                              radius: 5,
                            ),
                            title: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: theme.primaryTextColor),
                            ),
                            onTap: () => Navigator.pop(context, c),
                          );
                        },
                      ),
              ),
              ColoredBox(
                color: theme.pageBackground,
                child: const SizedBox(height: 8, width: double.infinity),
              ),
              InkWell(
                onTap: () => Navigator.pop(context),
                child: SizedBox(
                  height: 52,
                  width: double.infinity,
                  child: Center(
                    child: Text(
                      '取消',
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
