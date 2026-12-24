import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style conversation settings page (opened from `ChatPage`'s `•••`).
class ChatSettingsPage extends StatefulWidget {
  const ChatSettingsPage({
    super.key,
    required this.conversation,
    this.onChanged,
    this.onCleared,
  });

  final ConversationInfo conversation;
  final VoidCallback? onChanged;
  final VoidCallback? onCleared;

  @override
  State<ChatSettingsPage> createState() => _ChatSettingsPageState();
}

class _ChatSettingsPageState extends State<ChatSettingsPage> {
  late bool _isMuted;
  late bool _isPinned;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _isMuted = (widget.conversation.recvMsgOpt ?? 0) != 0;
    _isPinned = widget.conversation.isPinned ?? false;
  }

  Future<void> _toggleMute(bool value) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _isMuted = value;
    });
    try {
      await OpenIM.iMManager.conversationManager.setConversation(
        widget.conversation.conversationID,
        ConversationReq(recvMsgOpt: value ? 2 : 0),
      );
      widget.onChanged?.call();
    } catch (_) {
      if (mounted) setState(() => _isMuted = !value);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePin(bool value) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _isPinned = value;
    });
    try {
      await OpenIM.iMManager.conversationManager.setConversation(
        widget.conversation.conversationID,
        ConversationReq(isPinned: value),
      );
      widget.onChanged?.call();
    } catch (_) {
      if (mounted) setState(() => _isPinned = !value);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空聊天记录'),
        content: const Text('确定清空当前会话的全部聊天记录吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              '清空',
              style: TextStyle(color: ChatThemeData.of(context).dangerColor),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await OpenIM.iMManager.conversationManager
        .clearConversationAndDeleteAllMsg(
      conversationID: widget.conversation.conversationID,
    );
    widget.onCleared?.call();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清空聊天记录')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final info = widget.conversation;
    final name = info.showName?.trim().isNotEmpty == true
        ? info.showName!
        : (info.userID ?? info.groupID ?? info.conversationID);
    final idLabel = info.isGroupChat
        ? '群ID: ${info.groupID ?? info.conversationID}'
        : 'ID: ${info.userID ?? info.conversationID}';

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          info.isGroupChat ? '群聊信息' : '聊天信息',
          style: TextStyle(
            color: theme.primaryTextColor,
            fontSize: 17,
            fontWeight: FontWeight.w500,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: ColoredBox(
            color: theme.dividerColor,
            child: const SizedBox(height: 0.5, width: double.infinity),
          ),
        ),
      ),
      body: ListView(
        children: [
          Container(
            color: theme.surfaceColor,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                WeChatAvatar(
                  url: info.faceURL,
                  name: name,
                  size: 52,
                  radius: 6,
                  isGroup: info.isGroupChat,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.primaryTextColor,
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        idLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.secondaryTextColor,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _switchRow(
            theme: theme,
            label: '消息免打扰',
            value: _isMuted,
            onChanged: _toggleMute,
          ),
          ColoredBox(
            color: theme.surfaceColor,
            child: Divider(
              height: 0.5,
              thickness: 0.5,
              indent: 16,
              color: theme.dividerColor,
            ),
          ),
          _switchRow(
            theme: theme,
            label: '置顶聊天',
            value: _isPinned,
            onChanged: _togglePin,
          ),
          const SizedBox(height: 8),
          Material(
            color: theme.surfaceColor,
            child: InkWell(
              onTap: _confirmClear,
              child: SizedBox(
                height: 54,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '清空聊天记录',
                      style: TextStyle(
                        color: theme.dangerColor,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _switchRow({
    required ChatThemeData theme,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      color: theme.surfaceColor,
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: theme.primaryTextColor, fontSize: 16),
            ),
          ),
          CupertinoSwitch(
            value: value,
            activeTrackColor: theme.primaryColor,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
