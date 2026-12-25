import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/chat_controller.dart';
import '../theme/chat_theme.dart';
import '../widgets/chat_input_bar.dart';
import '../widgets/message_bubble.dart';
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
    this.onPickImage,
    this.onPickImages,
    this.onTakePhoto,
    this.onPickLocation,
    this.onPickFile,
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
    this.onMessageLongPress,
  });

  final ChatController controller;
  final String title;
  final Future<String?> Function()? onPickImage;
  final Future<List<String>> Function()? onPickImages;
  final Future<String?> Function()? onTakePhoto;
  final Future<({double latitude, double longitude, String description})?>
      Function()? onPickLocation;
  final Future<({String path, String name})?> Function()? onPickFile;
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
  final ValueChanged<Message>? onMessageLongPress;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _inputController = TextEditingController();
  final List<AtUserInfo> _pendingMentions = [];
  bool _mentionSheetOpen = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    widget.controller.scrollToBottomTick.addListener(_scrollToBottom);
    widget.controller.loadInitial();
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 160) {
      widget.controller.loadMore();
    }
  }

  @override
  void dispose() {
    widget.controller.scrollToBottomTick.removeListener(_scrollToBottom);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _inputController.dispose();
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
        title: ValueListenableBuilder<bool>(
          valueListenable: widget.controller.peerTyping,
          builder: (_, typing, __) => Text(
            typing ? '对方正在输入...' : widget.title,
            style: TextStyle(
              color: theme.primaryTextColor,
              fontSize: 17,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        actions: [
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
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          children: [
            Expanded(
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final messages = widget.controller.messages;
                if (widget.controller.isLoading && messages.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }

                return ListView.builder(
                  controller: _scrollController,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: messages.length +
                      (widget.controller.isLoadingMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index >= messages.length) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    }

                    final msg = messages[index];
                    final isSelf = widget.controller.isSelf(msg);
                    final isGroup = widget.controller.groupID != null &&
                        widget.controller.groupID!.isNotEmpty;
                    final showTime = _shouldShowTime(messages, index);
                    final bubble = MessageBubble(
                      key: msg.clientMsgID != null
                          ? ValueKey(msg.clientMsgID)
                          : null,
                      message: msg,
                      isSelf: isSelf,
                      showSenderName: isGroup && !isSelf,
                      showReadStatus: !isGroup && isSelf,
                      onTap: () => _handleMessageTap(context, msg),
                      onRetry: () => widget.controller.retrySend(msg),
                      onLongPress: () {
                        if (widget.onMessageLongPress != null) {
                          widget.onMessageLongPress!(msg);
                        } else {
                          _showDefaultActions(context, msg, isSelf);
                        }
                      },
                    );

                    if (!showTime) return bubble;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 12, bottom: 4),
                          child: Text(
                            _formatMessageTime(msg.sendTime),
                            style: TextStyle(
                              color: theme.secondaryTextColor,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        bubble,
                      ],
                    );
                  },
                );
              },
            ),
          ),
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
                    onPickLocation: widget.onPickLocation != null
                        ? _pickAndSendLocation
                        : null,
                    onPickFile:
                        widget.onPickFile != null ? _pickAndSendFile : null,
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
                  );
                },
              );
            },
          ),
        ],
      ),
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

  static String _formatMessageTime(int? millis) {
    if (millis == null || millis <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '$hh:$mm';
    }
    final month = dt.month.toString().padLeft(2, '0');
    final day = dt.day.toString().padLeft(2, '0');
    return '$month/$day $hh:$mm';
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
    for (final info in _pendingMentions) {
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
          );
        }
      case MessageType.merger:
        final elem = msg.mergeElem;
        if (elem != null) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => MergedMessagesPage(mergeElem: elem),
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
    }
  }

  void _showDefaultActions(BuildContext context, Message msg, bool isSelf) {
    final copyText = switch (msg.contentType) {
      MessageType.text => msg.textElem?.content,
      MessageType.atText => msg.atTextElem?.text,
      MessageType.quote => msg.quoteElem?.text,
      _ => null,
    };
    final canRevoke =
        isSelf && msg.contentType != MessageType.revokeMessageNotification;

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (copyText != null && copyText.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.copy_outlined),
                  title: const Text('复制'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Clipboard.setData(ClipboardData(text: copyText));
                  },
                ),
              if (msg.contentType != MessageType.revokeMessageNotification)
                ListTile(
                  leading: const Icon(Icons.format_quote_outlined),
                  title: const Text('引用'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    widget.controller.setQuoteMessage(msg);
                  },
                ),
              if (canRevoke)
                ListTile(
                  leading: const Icon(Icons.undo_outlined),
                  title: const Text('撤回'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    widget.controller.revokeMessage(msg);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('删除'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.controller.deleteMessage(msg);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
