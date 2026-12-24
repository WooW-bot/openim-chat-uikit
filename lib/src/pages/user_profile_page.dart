import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/contacts_controller.dart';
import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style friend profile page with remark editing, messaging, and delete.
class UserProfilePage extends StatefulWidget {
  const UserProfilePage({
    super.key,
    required this.friend,
    this.onSendMessage,
    this.onUpdated,
    this.onDeleted,
  });

  final FriendInfo friend;
  final VoidCallback? onSendMessage;
  final VoidCallback? onUpdated;
  final VoidCallback? onDeleted;

  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  late String _remark;

  @override
  void initState() {
    super.initState();
    _remark = widget.friend.remark?.trim() ?? '';
  }

  String get _userID => widget.friend.userID ?? widget.friend.friendUserID ?? '';

  String get _displayName {
    if (_remark.isNotEmpty) return _remark;
    return ContactsController.displayNameOf(widget.friend);
  }

  Future<void> _editRemark() async {
    final ctrl = TextEditingController(text: _remark);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('设置备注'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入备注名'),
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
    if (result == null || _userID.isEmpty) return;

    await OpenIM.iMManager.friendshipManager.updateFriends(
      UpdateFriendsReq(friendUserIDs: [_userID], remark: result),
    );
    if (!mounted) return;
    setState(() => _remark = result);
    widget.onUpdated?.call();
  }

  Future<void> _confirmDelete() async {
    if (_userID.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除好友'),
        content: Text('确定删除「$_displayName」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              '删除',
              style: TextStyle(color: ChatThemeData.of(context).dangerColor),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await OpenIM.iMManager.friendshipManager.deleteFriend(userID: _userID);
    widget.onDeleted?.call();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final nick = widget.friend.nickname?.trim() ?? '';

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.surfaceColor,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: ListView(
        children: [
          Container(
            color: theme.surfaceColor,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WeChatAvatar(
                  url: widget.friend.faceURL,
                  name: _displayName,
                  size: 64,
                  radius: 6,
                ),
                const SizedBox(width: 16),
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
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (_remark.isNotEmpty && nick.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '昵称：$nick',
                          style: TextStyle(
                            color: theme.secondaryTextColor,
                            fontSize: 13,
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        'ID: $_userID',
                        style: TextStyle(
                          color: theme.secondaryTextColor,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Material(
            color: theme.surfaceColor,
            child: InkWell(
              onTap: _editRemark,
              child: SizedBox(
                height: 54,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '设置备注',
                          style: TextStyle(
                            color: theme.primaryTextColor,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      if (_remark.isNotEmpty)
                        Text(
                          _remark,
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
          const SizedBox(height: 8),
          if (widget.onSendMessage != null)
            Material(
              color: theme.surfaceColor,
              child: InkWell(
                onTap: widget.onSendMessage,
                child: SizedBox(
                  height: 54,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.chat_bubble_outline_rounded,
                        color: theme.primaryColor,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '发消息',
                        style: TextStyle(
                          color: theme.primaryColor,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Material(
            color: theme.surfaceColor,
            child: InkWell(
              onTap: _confirmDelete,
              child: SizedBox(
                height: 54,
                child: Center(
                  child: Text(
                    '删除好友',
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
      ),
    );
  }
}
