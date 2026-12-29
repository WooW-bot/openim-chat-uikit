import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/contacts_controller.dart';
import '../theme/chat_theme.dart';
import '../widgets/group_mute_sheet.dart';
import '../widgets/wechat_action_sheet.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style user profile page supporting:
/// - friends (remark editing, blacklist, optional group mute, messaging, delete)
/// - non-friends (latest profile fetch + `添加到通讯录` friend request)
/// - self profile (read-only header, no self-destructive/illegal actions)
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
  late String _nickname;
  String? _faceURL;
  bool _isFriend = true;
  bool _relationChecked = false;
  bool _isBlacklisted = false;
  bool _blacklistBusy = false;
  bool _addingFriend = false;
  bool _canMuteInGroup = false;
  int _muteEndTime = 0;
  bool _muteBusy = false;

  String get _userID => widget.friend.userID ?? widget.friend.friendUserID ?? '';

  bool get _isSelf => _userID.isNotEmpty && _userID == OpenIM.iMManager.userID;

  String get _displayName {
    if (_remark.isNotEmpty) return _remark;
    if (_nickname.isNotEmpty) return _nickname;
    return ContactsController.displayNameOf(widget.friend);
  }

  @override
  void initState() {
    super.initState();
    _remark = widget.friend.remark?.trim() ?? '';
    _nickname = widget.friend.nickname?.trim() ?? '';
    _faceURL = widget.friend.faceURL;

    if (_isSelf) {
      final selfInfo = OpenIM.iMManager.userInfo;
      if ((selfInfo.nickname?.trim() ?? '').isNotEmpty) {
        _nickname = selfInfo.nickname!.trim();
      }
      if ((selfInfo.faceURL?.trim() ?? '').isNotEmpty) {
        _faceURL = selfInfo.faceURL;
      }
      _isFriend = false;
      _relationChecked = true;
    } else {
      _loadRelationAndProfile();
      _loadBlacklistStatus();
      _loadGroupMuteStatus();
    }
  }

  Future<void> _loadRelationAndProfile() async {
    if (_userID.isEmpty) {
      if (mounted) setState(() => _relationChecked = true);
      return;
    }
    try {
      final friends = await OpenIM.iMManager.friendshipManager.getFriendsInfo(
        userIDList: [_userID],
        filterBlack: false,
      );
      if (!mounted) return;
      if (friends.isNotEmpty) {
        final f = friends.first;
        setState(() {
          _isFriend = true;
          _relationChecked = true;
          if ((f.remark?.trim() ?? '').isNotEmpty) {
            _remark = f.remark!.trim();
          }
          if ((f.nickname?.trim() ?? '').isNotEmpty) {
            _nickname = f.nickname!.trim();
          }
          if ((f.faceURL?.trim() ?? '').isNotEmpty) {
            _faceURL = f.faceURL;
          }
        });
        return;
      }

      final checks = await OpenIM.iMManager.friendshipManager.checkFriend(
        userIDList: [_userID],
      );
      final isFriend =
          checks.any((c) => c.userID == _userID && c.result == 1);
      final users = await OpenIM.iMManager.userManager.getUsersInfo(
        userIDList: [_userID],
      );
      if (!mounted) return;
      setState(() {
        _isFriend = isFriend;
        _relationChecked = true;
        if (users.isNotEmpty) {
          final u = users.first;
          if ((u.nickname?.trim() ?? '').isNotEmpty) {
            _nickname = u.nickname!.trim();
          }
          if ((u.faceURL?.trim() ?? '').isNotEmpty) {
            _faceURL = u.faceURL;
          }
        }
      });
    } catch (e) {
      debugPrint('UserProfilePage._loadRelationAndProfile failed: $e');
      if (mounted) setState(() => _relationChecked = true);
    }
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
      final confirmed = await showWeChatActionSheet<bool>(
        context: context,
        title: '确定将「$_displayName」加入黑名单吗？加入后将不再接收对方的消息。',
        items: const [
          WeChatActionSheetItem<bool>(
            label: '加入黑名单',
            value: true,
            isDestructive: true,
          ),
        ],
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

  Future<void> _sendFriendRequest() async {
    if (_addingFriend || _userID.isEmpty) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _WeChatInputDialog(
        title: '申请添加好友',
        hintText: '验证消息（选填）',
        confirmLabel: '发送',
      ),
    );
    if (reason == null || !mounted) return;

    setState(() => _addingFriend = true);
    try {
      await OpenIM.iMManager.friendshipManager.addFriend(
        userID: _userID,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('已发送好友申请'),
            duration: Duration(seconds: 2),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('发送失败: $e')));
    } finally {
      if (mounted) setState(() => _addingFriend = false);
    }
  }

  Future<void> _editRemark() async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _WeChatInputDialog(
        title: '设置备注',
        initialValue: _remark,
        hintText: '输入备注名',
        confirmLabel: '保存',
      ),
    );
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
    final confirmed = await showWeChatActionSheet<bool>(
      context: context,
      title: '确定删除「$_displayName」吗？',
      items: const [
        WeChatActionSheetItem<bool>(
          label: '删除',
          value: true,
          isDestructive: true,
        ),
      ],
    );
    if (confirmed != true) return;

    await OpenIM.iMManager.friendshipManager.deleteFriend(userID: _userID);
    widget.onDeleted?.call();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final nick = _nickname;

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
                  url: _faceURL,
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
                      if (_userID.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'ID: $_userID',
                          style: TextStyle(
                            color: theme.secondaryTextColor,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!_isSelf) ...[
            if (_isFriend) ...[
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
            ] else
              const SizedBox(height: 8),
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
            if (_relationChecked && !_isFriend)
              Material(
                color: theme.surfaceColor,
                child: InkWell(
                  onTap: _addingFriend ? null : _sendFriendRequest,
                  child: SizedBox(
                    height: 54,
                    child: Center(
                      child: _addingFriend
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: theme.primaryColor,
                              ),
                            )
                          : Text(
                              '添加到通讯录',
                              style: TextStyle(
                                color: theme.primaryColor,
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                    ),
                  ),
                ),
              )
            else if (widget.onSendMessage != null)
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
            if (_relationChecked && _isFriend) ...[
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
          ],
        ],
      ),
    );
  }
}

/// Self-owning input dialog so [TextEditingController] is disposed only after
/// the dialog route's exit animation completes.
class _WeChatInputDialog extends StatefulWidget {
  const _WeChatInputDialog({
    required this.title,
    required this.hintText,
    required this.confirmLabel,
    this.initialValue = '',
  });

  final String title;
  final String hintText;
  final String confirmLabel;
  final String initialValue;

  @override
  State<_WeChatInputDialog> createState() => _WeChatInputDialogState();
}

class _WeChatInputDialogState extends State<_WeChatInputDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    return Dialog(
      backgroundColor: theme.surfaceColor,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _ctrl,
                    autofocus: true,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 15,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.hintText,
                      hintStyle: TextStyle(
                        color: theme.hintTextColor,
                        fontSize: 14,
                      ),
                      isDense: true,
                      filled: true,
                      fillColor: theme.pageBackground,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
            SizedBox(
              height: 50,
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => Navigator.pop(context),
                      child: Center(
                        child: Text(
                          '取消',
                          style: TextStyle(
                            color: theme.primaryTextColor,
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                  VerticalDivider(
                    width: 0.5,
                    thickness: 0.5,
                    color: theme.dividerColor,
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () => Navigator.pop(context, _ctrl.text.trim()),
                      child: Center(
                        child: Text(
                          widget.confirmLabel,
                          style: TextStyle(
                            color: theme.primaryColor,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
