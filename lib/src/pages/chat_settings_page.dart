import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style conversation settings page (opened from `ChatPage`'s `•••`).
///
/// For group chats, also shows a member avatar grid, group rename, and quit/
/// dismiss actions.
class ChatSettingsPage extends StatefulWidget {
  const ChatSettingsPage({
    super.key,
    required this.conversation,
    this.onChanged,
    this.onCleared,
    this.onLeftGroup,
  });

  final ConversationInfo conversation;
  final VoidCallback? onChanged;
  final VoidCallback? onCleared;
  final VoidCallback? onLeftGroup;

  @override
  State<ChatSettingsPage> createState() => _ChatSettingsPageState();
}

class _ChatSettingsPageState extends State<ChatSettingsPage> {
  late bool _isMuted;
  late bool _isPinned;
  late String _displayName;
  bool _busy = false;
  List<GroupMembersInfo> _members = const [];

  bool get _isGroup =>
      widget.conversation.isGroupChat &&
      (widget.conversation.groupID?.isNotEmpty ?? false);

  @override
  void initState() {
    super.initState();
    final info = widget.conversation;
    _isMuted = (info.recvMsgOpt ?? 0) != 0;
    _isPinned = info.isPinned ?? false;
    _displayName = info.showName?.trim().isNotEmpty == true
        ? info.showName!
        : (info.userID ?? info.groupID ?? info.conversationID);
    if (_isGroup) {
      _loadMembers();
    }
  }

  Future<void> _loadMembers() async {
    try {
      final list = await OpenIM.iMManager.groupManager.getGroupMemberList(
        groupID: widget.conversation.groupID!,
        count: 10,
      );
      if (!mounted) return;
      setState(() => _members = list);
    } catch (_) {}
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

  Future<void> _renameGroup() async {
    final gid = widget.conversation.groupID;
    if (gid == null || gid.isEmpty) return;

    final ctrl = TextEditingController(text: _displayName);
    final nextName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('修改群聊名称'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入新群名'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, ctrl.text.trim()),
            child: Text(
              '保存',
              style: TextStyle(color: ChatThemeData.of(context).primaryColor),
            ),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (nextName == null || nextName.isEmpty) return;

    await OpenIM.iMManager.groupManager.setGroupInfo(
      GroupInfo(groupID: gid, groupName: nextName),
    );
    if (!mounted) return;
    setState(() => _displayName = nextName);
    widget.onChanged?.call();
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

  Future<void> _confirmQuitOrDismiss() async {
    final gid = widget.conversation.groupID;
    if (gid == null || gid.isEmpty) return;

    final selfId = OpenIM.iMManager.userID;
    final isOwner = _members.any((m) => m.userID == selfId && m.roleLevel == 100);
    final actionLabel = isOwner ? '解散群聊' : '退出群聊';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(actionLabel),
        content: Text('确定要$actionLabel吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              actionLabel,
              style: TextStyle(color: ChatThemeData.of(context).dangerColor),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    if (isOwner) {
      await OpenIM.iMManager.groupManager.dismissGroup(groupID: gid);
    } else {
      await OpenIM.iMManager.groupManager.quitGroup(groupID: gid);
    }
    widget.onLeftGroup?.call();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final info = widget.conversation;
    final idLabel = _isGroup
        ? '群ID: ${info.groupID ?? info.conversationID}'
        : 'ID: ${info.userID ?? info.conversationID}';
    final selfId = OpenIM.iMManager.userID;
    final isOwner = _members.any((m) => m.userID == selfId && m.roleLevel == 100);

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          _isGroup ? '群聊信息' : '聊天信息',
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
                  name: _displayName,
                  size: 52,
                  radius: 6,
                  isGroup: _isGroup,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _displayName,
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
          if (_isGroup && _members.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              color: theme.surfaceColor,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Wrap(
                spacing: 14,
                runSpacing: 12,
                children: [
                  for (final m in _members)
                    SizedBox(
                      width: 52,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          WeChatAvatar(
                            url: m.faceURL,
                            name: m.nickname ?? m.userID,
                            size: 46,
                            radius: 6,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            m.nickname?.trim().isNotEmpty == true
                                ? m.nickname!
                                : (m.userID ?? ''),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.secondaryTextColor,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (_isGroup) ...[
            const SizedBox(height: 8),
            Material(
              color: theme.surfaceColor,
              child: InkWell(
                onTap: _renameGroup,
                child: SizedBox(
                  height: 54,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '群聊名称',
                            style: TextStyle(
                              color: theme.primaryTextColor,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Text(
                          _displayName,
                          style: TextStyle(
                            color: theme.secondaryTextColor,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: theme.hintTextColor,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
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
          if (_isGroup) ...[
            const SizedBox(height: 8),
            Material(
              color: theme.surfaceColor,
              child: InkWell(
                onTap: _confirmQuitOrDismiss,
                child: SizedBox(
                  height: 54,
                  child: Center(
                    child: Text(
                      isOwner ? '解散群聊' : '退出群聊',
                      style: TextStyle(
                        color: theme.dangerColor,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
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
