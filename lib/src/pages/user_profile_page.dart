import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/contacts_controller.dart';
import '../theme/chat_theme.dart';
import '../widgets/group_mute_sheet.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style friend profile page with remark editing, blacklist toggle,
/// optional group-member mute action (when opened from a group chat), messaging,
/// and delete.
class UserProfilePage extends StatefulWidget {
  const UserProfilePage({
    super.key,
    required this.friend,
    this.groupID,
    this.onSendMessage,
    this.onUpdated,
    this.onDeleted,
  });

  final FriendInfo friend;
  final String? groupID;
  final VoidCallback? onSendMessage;
  final VoidCallback? onUpdated;
  final VoidCallback? onDeleted;

  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  late String _remark;
  bool _isBlacklisted = false;
  bool _blacklistBusy = false;
  bool _canMuteInGroup = false;
  int _muteEndTime = 0;
  bool _muteBusy = false;

  @override
  void initState() {
    super.initState();
    _remark = widget.friend.remark?.trim() ?? '';
    _loadBlacklistStatus();
    _loadGroupMuteStatus();
  }

  Future<void> _loadGroupMuteStatus() async {
    final gid = widget.groupID;
    final selfId = OpenIM.iMManager.userID;
    if (gid == null || gid.isEmpty || _userID.isEmpty || _userID == selfId) {
      return;
    }
    try {
      final list = await OpenIM.iMManager.groupManager.getGroupMembersInfo(
        groupID: gid,
        userIDList: [selfId, _userID],
      );
      if (!mounted) return;
      final selfMember = list.where((m) => m.userID == selfId).firstOrNull;
      final targetMember = list.where((m) => m.userID == _userID).firstOrNull;
      if (selfMember == null || targetMember == null) return;
      final selfRole = selfMember.roleLevel ?? 20;
      final targetRole = targetMember.roleLevel ?? 20;
      final canMute = (selfRole == 100 && targetRole != 100) ||
          (selfRole == 60 && targetRole == 20);
      setState(() {
        _canMuteInGroup = canMute;
        _muteEndTime = targetMember.muteEndTime ?? 0;
      });
    } catch (e) {
      debugPrint('UserProfilePage._loadGroupMuteStatus failed: $e');
    }
  }

  Future<void> _editGroupMute() async {
    final gid = widget.groupID;
    if (_muteBusy || gid == null || gid.isEmpty || _userID.isEmpty) return;
    final isMuted = _muteEndTime > DateTime.now().millisecondsSinceEpoch;
    final seconds = await showGroupMuteDurationSheet(
      context,
      displayName: _displayName,
      isMuted: isMuted,
    );
    if (seconds == null || !mounted) return;

    setState(() => _muteBusy = true);
    try {
      await OpenIM.iMManager.groupManager.changeGroupMemberMute(
        groupID: gid,
        userID: _userID,
        seconds: seconds,
      );
      if (!mounted) return;
      setState(() {
        _muteEndTime = seconds == 0
            ? 0
            : DateTime.now().millisecondsSinceEpoch + seconds * 1000;
      });
      widget.onUpdated?.call();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(seconds == 0 ? '已解除禁言' : '已设置禁言'),
            duration: const Duration(seconds: 2),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('操作失败: $e')));
    } finally {
      if (mounted) setState(() => _muteBusy = false);
    }
  }

  Future<void> _loadBlacklistStatus() async {
    if (_userID.isEmpty) return;
    try {
      final list = await OpenIM.iMManager.friendshipManager.getBlacklist();
      if (!mounted) return;
      final blocked = list.any((b) => b.userID == _userID);
      if (blocked != _isBlacklisted) {
        setState(() => _isBlacklisted = blocked);
      }
    } catch (e) {
      debugPrint('UserProfilePage._loadBlacklistStatus failed: $e');
    }
  }

  Future<void> _toggleBlacklist(bool value) async {
    if (_blacklistBusy || _userID.isEmpty) return;
    if (value) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('加入黑名单'),
          content: Text('确定将「$_displayName」加入黑名单吗？加入后将不再接收对方的消息。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(
                '确定',
                style: TextStyle(color: ChatThemeData.of(context).dangerColor),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() {
      _blacklistBusy = true;
      _isBlacklisted = value;
    });

    try {
      if (value) {
        await OpenIM.iMManager.friendshipManager.addBlacklist(userID: _userID);
      } else {
        await OpenIM.iMManager.friendshipManager
            .removeBlacklist(userID: _userID);
      }
      if (!mounted) return;
      widget.onUpdated?.call();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(value ? '已加入黑名单' : '已移出黑名单'),
            duration: const Duration(seconds: 2),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBlacklisted = !value);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('操作失败: $e')));
    } finally {
      if (mounted) setState(() => _blacklistBusy = false);
    }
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
          Divider(
            height: 0.5,
            thickness: 0.5,
            indent: 16,
            color: theme.dividerColor,
          ),
          Material(
            color: theme.surfaceColor,
            child: SizedBox(
              height: 54,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '加入黑名单',
                        style: TextStyle(
                          color: theme.primaryTextColor,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    CupertinoSwitch(
                      value: _isBlacklisted,
                      activeTrackColor: theme.primaryColor,
                      onChanged: _blacklistBusy ? null : _toggleBlacklist,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_canMuteInGroup) ...[
            Divider(
              height: 0.5,
              thickness: 0.5,
              indent: 16,
              color: theme.dividerColor,
            ),
            Material(
              color: theme.surfaceColor,
              child: InkWell(
                onTap: _muteBusy ? null : _editGroupMute,
                child: SizedBox(
                  height: 54,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '设置禁言',
                            style: TextStyle(
                              color: theme.primaryTextColor,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Text(
                          formatMuteUntilLabel(_muteEndTime) ?? '未禁言',
                          style: TextStyle(
                            color: formatMuteUntilLabel(_muteEndTime) != null
                                ? theme.dangerColor
                                : theme.secondaryTextColor,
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
