import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../event_bridge.dart';
import '../theme/chat_theme.dart';
import '../widgets/wechat_action_sheet.dart';
import '../widgets/wechat_avatar.dart';
import 'chat_history_search_page.dart';
import 'group_members_page.dart';
import 'group_requests_page.dart';

/// WeChat-style conversation settings page (opened from `ChatPage`'s `•••`).
///
/// For group chats, also shows a member avatar grid, group rename, and quit/
/// dismiss actions.
class ChatSettingsPage extends StatefulWidget {
  const ChatSettingsPage({
    super.key,
    required this.conversation,
    this.availableFriends = const [],
    this.onChanged,
    this.onCleared,
    this.onLeftGroup,
    this.onTapSearchResult,
  });

  final ConversationInfo conversation;
  final List<FriendInfo> availableFriends;
  final VoidCallback? onChanged;
  final VoidCallback? onCleared;
  final VoidCallback? onLeftGroup;
  final ValueChanged<Message>? onTapSearchResult;

  @override
  State<ChatSettingsPage> createState() => _ChatSettingsPageState();
}

class _ChatSettingsPageState extends State<ChatSettingsPage> {
  late bool _isMuted;
  late bool _isPinned;
  late bool _isPrivateChat;
  late int _burnDuration;
  late String _displayName;
  GroupInfo? _groupInfo;
  bool _busy = false;
  List<GroupMembersInfo> _members = const [];
  StreamSubscription<List<ConversationInfo>>? _convSub;

  static const List<({String label, int seconds})> _burnPresets = [
    (label: '30 秒', seconds: 30),
    (label: '5 分钟', seconds: 300),
    (label: '1 小时', seconds: 3600),
    (label: '1 天', seconds: 86400),
  ];

  bool get _isGroup =>
      widget.conversation.isGroupChat &&
      (widget.conversation.groupID?.isNotEmpty ?? false);

  @override
  void initState() {
    super.initState();
    final info = widget.conversation;
    _isMuted = (info.recvMsgOpt ?? 0) != 0;
    _isPinned = info.isPinned ?? false;
    _isPrivateChat = info.isPrivateChat ?? false;
    _burnDuration =
        (info.burnDuration ?? 0) > 0 ? info.burnDuration! : 30;
    _displayName = info.showName?.trim().isNotEmpty == true
        ? info.showName!
        : (info.userID ?? info.groupID ?? info.conversationID);
    if (_isGroup) {
      _loadMembers();
      _loadGroupInfo();
    }
    _loadLatestConversation();
    _convSub = UIKitEventBridge.instance.conversationsChanged.listen((list) {
      if (!mounted || _busy) return;
      for (final c in list) {
        if (c.conversationID != widget.conversation.conversationID) continue;
        final nextMuted = (c.recvMsgOpt ?? 0) != 0;
        final nextPinned = c.isPinned ?? false;
        final nextPrivate = c.isPrivateChat ?? false;
        final nextBurn =
            (c.burnDuration ?? 0) > 0 ? c.burnDuration! : _burnDuration;
        if (nextMuted != _isMuted ||
            nextPinned != _isPinned ||
            nextPrivate != _isPrivateChat ||
            nextBurn != _burnDuration) {
          setState(() {
            _isMuted = nextMuted;
            _isPinned = nextPinned;
            _isPrivateChat = nextPrivate;
            _burnDuration = nextBurn;
          });
        }
        break;
      }
    });
  }

  @override
  void dispose() {
    _convSub?.cancel();
    super.dispose();
  }

  Future<void> _loadLatestConversation() async {
    final info = widget.conversation;
    final sourceID = _isGroup ? info.groupID : info.userID;
    final sessionType =
        info.conversationType ??
        (_isGroup ? ConversationType.superGroup : ConversationType.single);
    if (sourceID == null || sourceID.isEmpty) return;
    try {
      final latest = await OpenIM.iMManager.conversationManager
          .getOneConversation(sourceID: sourceID, sessionType: sessionType);
      if (!mounted || _busy) return;
      final nextMuted = (latest.recvMsgOpt ?? 0) != 0;
      final nextPinned = latest.isPinned ?? false;
      final nextPrivate = latest.isPrivateChat ?? false;
      final nextBurn =
          (latest.burnDuration ?? 0) > 0 ? latest.burnDuration! : _burnDuration;
      if (nextMuted != _isMuted ||
          nextPinned != _isPinned ||
          nextPrivate != _isPrivateChat ||
          nextBurn != _burnDuration) {
        setState(() {
          _isMuted = nextMuted;
          _isPinned = nextPinned;
          _isPrivateChat = nextPrivate;
          _burnDuration = nextBurn;
        });
      }
    } catch (e) {
      debugPrint('ChatSettingsPage._loadLatestConversation failed: $e');
    }
  }

  Future<void> _loadGroupInfo() async {
    try {
      final list = await OpenIM.iMManager.groupManager.getGroupsInfo(
        groupIDList: [widget.conversation.groupID!],
      );
      if (!mounted || list.isEmpty) return;
      setState(() => _groupInfo = list.first);
    } catch (_) {}
  }

  Future<void> _loadMembers() async {
    final gid = widget.conversation.groupID;
    if (gid == null || gid.isEmpty) return;
    try {
      final list = await OpenIM.iMManager.groupManager.getGroupMemberList(
        groupID: gid,
        count: 100,
      );
      final merged = [...list];
      final selfId = OpenIM.iMManager.userID;
      if (selfId.isNotEmpty && !merged.any((m) => m.userID == selfId)) {
        try {
          final selfList =
              await OpenIM.iMManager.groupManager.getGroupMembersInfo(
            groupID: gid,
            userIDList: [selfId],
          );
          merged.addAll(selfList);
        } catch (_) {}
      }
      if (!mounted) return;
      merged.sort((a, b) => (b.roleLevel ?? 0).compareTo(a.roleLevel ?? 0));
      setState(() => _members = merged);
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
    } catch (e) {
      debugPrint('ChatSettingsPage._toggleMute failed: $e');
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
    } catch (e) {
      debugPrint('ChatSettingsPage._togglePin failed: $e');
      if (mounted) setState(() => _isPinned = !value);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePrivateChat(bool value) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _isPrivateChat = value;
    });
    try {
      await OpenIM.iMManager.conversationManager.setConversation(
        widget.conversation.conversationID,
        ConversationReq(
          isPrivateChat: value,
          burnDuration: _burnDuration,
        ),
      );
      widget.onChanged?.call();
    } catch (e) {
      debugPrint('ChatSettingsPage._togglePrivateChat failed: $e');
      if (mounted) setState(() => _isPrivateChat = !value);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatBurnLabel(int seconds) {
    for (final p in _burnPresets) {
      if (p.seconds == seconds) return p.label;
    }
    if (seconds % 86400 == 0) return '${seconds ~/ 86400} 天';
    if (seconds % 3600 == 0) return '${seconds ~/ 3600} 小时';
    if (seconds % 60 == 0) return '${seconds ~/ 60} 分钟';
    return '$seconds 秒';
  }

  Future<void> _pickBurnDuration() async {
    if (_busy) return;
    final selected = await showWeChatActionSheet<int>(
      context: context,
      title: '设置消息已读后销毁时间',
      items: [
        for (final preset in _burnPresets)
          WeChatActionSheetItem(
            label: preset.label,
            value: preset.seconds,
            isSelected: _burnDuration == preset.seconds,
          ),
      ],
    );
    if (selected == null || selected == _burnDuration || !mounted) return;
    final previous = _burnDuration;
    setState(() {
      _busy = true;
      _burnDuration = selected;
    });
    try {
      await OpenIM.iMManager.conversationManager.setConversation(
        widget.conversation.conversationID,
        ConversationReq(
          isPrivateChat: _isPrivateChat,
          burnDuration: selected,
        ),
      );
      widget.onChanged?.call();
    } catch (e) {
      debugPrint('ChatSettingsPage._pickBurnDuration failed: $e');
      if (mounted) {
        setState(() => _burnDuration = previous);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('操作失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleGroupMute(bool value) async {
    final gid = widget.conversation.groupID;
    if (gid == null || gid.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await OpenIM.iMManager.groupManager.changeGroupMute(
        groupID: gid,
        mute: value,
      );
      await _loadGroupInfo();
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('操作失败: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editAnnouncement() async {
    final gid = widget.conversation.groupID;
    if (gid == null || gid.isEmpty) return;
    final ctrl = TextEditingController(text: _groupInfo?.notification ?? '');
    final next = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('群公告'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(hintText: '输入群公告'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, ctrl.text.trim()),
            child: Text(
              '保存',
              style: TextStyle(color: ChatThemeData.of(context).primaryColor),
            ),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (next == null) return;
    await OpenIM.iMManager.groupManager.setGroupInfo(
      GroupInfo(groupID: gid, notification: next),
    );
    await _loadGroupInfo();
    widget.onChanged?.call();
  }

  Future<void> _editMyGroupNickname() async {
    final gid = widget.conversation.groupID;
    final selfId = OpenIM.iMManager.userID;
    if (gid == null || gid.isEmpty) return;
    var current = _members
            .where((m) => m.userID == selfId)
            .map((m) => m.nickname ?? '')
            .firstOrNull ??
        '';
    if (current.isEmpty) {
      try {
        final selfList = await OpenIM.iMManager.groupManager
            .getGroupMembersInfo(groupID: gid, userIDList: [selfId]);
        if (selfList.isNotEmpty) {
          current = selfList.first.nickname ?? '';
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final ctrl = TextEditingController(text: current);
    final next = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('我在本群的昵称'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入群昵称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, ctrl.text.trim()),
            child: Text(
              '保存',
              style: TextStyle(color: ChatThemeData.of(context).primaryColor),
            ),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (next == null) return;
    await OpenIM.iMManager.groupManager.setGroupMemberInfo(
      groupMembersInfo: SetGroupMemberInfo(
        groupID: gid,
        userID: selfId,
        nickname: next,
      ),
    );
    await _loadMembers();
    widget.onChanged?.call();
  }

  Future<void> _pickJoinVerification() async {
    final gid = widget.conversation.groupID;
    if (gid == null || gid.isEmpty) return;
    final current = _groupInfo?.needVerification;
    final picked = await showWeChatActionSheet<int>(
      context: context,
      title: '进群验证方式',
      items: [
        WeChatActionSheetItem(
          label: '允许任何人直接加群',
          value: 2,
          isSelected: current == 2,
        ),
        WeChatActionSheetItem(
          label: '需要验证（邀请直接进）',
          value: 0,
          isSelected: current == 0,
        ),
        WeChatActionSheetItem(
          label: '所有进群均需验证',
          value: 1,
          isSelected: current == 1,
        ),
      ],
    );
    if (picked == null) return;
    await OpenIM.iMManager.groupManager.setGroupInfo(
      GroupInfo(groupID: gid, needVerification: picked),
    );
    await _loadGroupInfo();
    widget.onChanged?.call();
  }

  bool get _canManageMembers {
    final selfId = OpenIM.iMManager.userID;
    return _members.any(
      (m) => m.userID == selfId && (m.roleLevel == 100 || m.roleLevel == 60),
    );
  }

  Future<void> _inviteFriends() async {
    final gid = widget.conversation.groupID;
    if (gid == null || gid.isEmpty) return;

    final memberIds = _members.map((m) => m.userID).whereType<String>().toSet();
    final candidates = widget.availableFriends
        .where((f) => !memberIds.contains(f.userID ?? f.friendUserID))
        .toList();
    if (candidates.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有可邀请的好友')),
      );
      return;
    }

    final selected = <String>{};
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '邀请好友进群',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                    ),
                    TextButton(
                      onPressed: selected.isEmpty
                          ? null
                          : () => Navigator.pop(ctx, true),
                      child: Text('确定(${selected.length})'),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final f in candidates)
                      CheckboxListTile(
                        value: selected
                            .contains(f.userID ?? f.friendUserID ?? ''),
                        title: Text(
                          f.remark?.trim().isNotEmpty == true
                              ? f.remark!
                              : (f.nickname ?? f.userID ?? ''),
                        ),
                        onChanged: (checked) {
                          final id = f.userID ?? f.friendUserID ?? '';
                          if (id.isEmpty) return;
                          setModalState(() {
                            if (checked == true) {
                              selected.add(id);
                            } else {
                              selected.remove(id);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || selected.isEmpty) return;

    await OpenIM.iMManager.groupManager.inviteUserToGroup(
      groupID: gid,
      userIDList: selected.toList(),
    );
    widget.onChanged?.call();
    await _loadMembers();
  }

  void _openMembersPage({bool kickMode = false}) {
    final gid = widget.conversation.groupID;
    if (gid == null || gid.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GroupMembersPage(
          groupID: gid,
          canKick: _canManageMembers,
          kickMode: kickMode,
          onChanged: () {
            _loadMembers();
            widget.onChanged?.call();
          },
        ),
      ),
    );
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
                      GestureDetector(
                        onTap: _isGroup && info.groupID?.isNotEmpty == true
                            ? () {
                                Clipboard.setData(
                                  ClipboardData(text: info.groupID!),
                                );
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    const SnackBar(
                                      content: Text('已复制群ID'),
                                      duration: Duration(seconds: 2),
                                    ),
                                  );
                              }
                            : null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                idLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.secondaryTextColor,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            if (_isGroup) ...[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.copy_rounded,
                                size: 13,
                                color: theme.secondaryTextColor,
                              ),
                            ],
                          ],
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
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      children: [
                        for (final m in _members.take(10))
                          SizedBox(
                            width: 52,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  alignment: Alignment.bottomCenter,
                                  children: [
                                    WeChatAvatar(
                                      url: m.faceURL,
                                      name: m.nickname ?? m.userID,
                                      size: 46,
                                      radius: 6,
                                    ),
                                    if (m.roleLevel == 100 || m.roleLevel == 60)
                                      Positioned(
                                        bottom: -1,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: m.roleLevel == 100
                                                ? const Color(0xFFFA9D3B)
                                                : const Color(0xFF10AEFF),
                                            borderRadius:
                                                BorderRadius.circular(3),
                                            border: Border.all(
                                              color: theme.surfaceColor,
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Text(
                                            m.roleLevel == 100 ? '群主' : '管理员',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 8.5,
                                              height: 1.1,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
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
                        if (widget.availableFriends.isNotEmpty)
                          _gridActionTile(
                            theme: theme,
                            icon: Icons.add_rounded,
                            onTap: _inviteFriends,
                          ),
                        if (_canManageMembers)
                          _gridActionTile(
                            theme: theme,
                            icon: Icons.remove_rounded,
                            onTap: () => _openMembersPage(kickMode: true),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: () => _openMembersPage(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '查看更多群成员',
                            style: TextStyle(
                              color: theme.secondaryTextColor,
                              fontSize: 13,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: theme.secondaryTextColor,
                          ),
                        ],
                      ),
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
            ColoredBox(
              color: theme.surfaceColor,
              child: Divider(
                height: 0.5,
                thickness: 0.5,
                indent: 16,
                color: theme.dividerColor,
              ),
            ),
            _navRow(
              theme: theme,
              label: '群公告',
              trailing: _groupInfo?.notification?.trim().isNotEmpty == true
                  ? '已设置'
                  : '未设置',
              onTap: _canManageMembers ? _editAnnouncement : null,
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
            _navRow(
              theme: theme,
              label: '我在本群的昵称',
              onTap: _editMyGroupNickname,
            ),
            if (_canManageMembers) ...[
              ColoredBox(
                color: theme.surfaceColor,
                child: Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 16,
                  color: theme.dividerColor,
                ),
              ),
              _navRow(
                theme: theme,
                label: '入群申请',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => GroupRequestsPage(
                        groupID: info.groupID,
                        onChanged: () {
                          _loadMembers();
                          widget.onChanged?.call();
                        },
                      ),
                    ),
                  );
                },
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
                label: '全员禁言',
                value: (_groupInfo?.status ?? 0) == 3,
                onChanged: _toggleGroupMute,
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
              _navRow(
                theme: theme,
                label: '进群验证',
                trailing: switch (_groupInfo?.needVerification) {
                  2 => '允许直接进群',
                  1 => '均需验证',
                  _ => '申请需验证',
                },
                onTap: _pickJoinVerification,
              ),
            ],
          ],
          const SizedBox(height: 8),
          Material(
            color: theme.surfaceColor,
            child: InkWell(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ChatHistorySearchPage(
                      conversationID: info.conversationID,
                      onTapMessage: (msg) {
                        Navigator.of(context).pop();
                        if (widget.onTapSearchResult != null) {
                          widget.onTapSearchResult!(msg);
                        } else {
                          Navigator.of(context).pop(msg);
                        }
                      },
                    ),
                  ),
                );
              },
              child: SizedBox(
                height: 54,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '查找聊天内容',
                          style: TextStyle(
                            color: theme.primaryTextColor,
                            fontSize: 16,
                          ),
                        ),
                      ),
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
          if (!_isGroup) ...[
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
              label: '阅后即焚',
              value: _isPrivateChat,
              onChanged: _togglePrivateChat,
            ),
            if (_isPrivateChat) ...[
              ColoredBox(
                color: theme.surfaceColor,
                child: Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 16,
                  color: theme.dividerColor,
                ),
              ),
              Material(
                color: theme.surfaceColor,
                child: InkWell(
                  onTap: _pickBurnDuration,
                  child: SizedBox(
                    height: 54,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '销毁时间',
                              style: TextStyle(
                                color: theme.primaryTextColor,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Text(
                            _formatBurnLabel(_burnDuration),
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
          ],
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

  Widget _gridActionTile({
    required ChatThemeData theme,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 52,
        child: Container(
          width: 46,
          height: 46,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: theme.dividerColor,
              width: 1,
            ),
          ),
          child: Icon(icon, color: theme.secondaryTextColor, size: 24),
        ),
      ),
    );
  }

  Widget _navRow({
    required ChatThemeData theme,
    required String label,
    String? trailing,
    VoidCallback? onTap,
  }) {
    return Material(
      color: theme.surfaceColor,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 54,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (trailing != null)
                  Text(
                    trailing,
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 14,
                    ),
                  ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: theme.hintTextColor,
                    size: 20,
                  ),
                ],
              ],
            ),
          ),
        ),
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
