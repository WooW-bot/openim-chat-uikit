import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/group_mute_sheet.dart';
import '../widgets/wechat_avatar.dart';

/// Full group members list page with optional kick mode for owners/admins.
class GroupMembersPage extends StatefulWidget {
  const GroupMembersPage({
    super.key,
    required this.groupID,
    this.title = '群成员',
    this.canKick = false,
    this.kickMode = false,
    this.onChanged,
  });

  final String groupID;
  final String title;
  final bool canKick;
  final bool kickMode;
  final VoidCallback? onChanged;

  @override
  State<GroupMembersPage> createState() => _GroupMembersPageState();
}

class _GroupMembersPageState extends State<GroupMembersPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  final List<GroupMembersInfo> _members = [];
  String _query = '';
  bool _loading = true;
  late bool _kickMode;

  @override
  void initState() {
    super.initState();
    _kickMode = widget.kickMode;
    _searchCtrl.addListener(() {
      final next = _searchCtrl.text.trim().toLowerCase();
      if (next != _query) setState(() => _query = next);
    });
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await OpenIM.iMManager.groupManager.getGroupMemberList(
        groupID: widget.groupID,
        count: 500,
      );
      if (!mounted) return;
      _members
        ..clear()
        ..addAll(list)
        ..sort((a, b) => (b.roleLevel ?? 0).compareTo(a.roleLevel ?? 0));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmKick(GroupMembersInfo member) async {
    final uid = member.userID;
    if (uid == null || uid.isEmpty) return;
    final name = _nameOf(member);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('移除群成员'),
        content: Text('确定将「$name」移出群聊吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              '移除',
              style: TextStyle(color: ChatThemeData.of(context).dangerColor),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await OpenIM.iMManager.groupManager.kickGroupMember(
      groupID: widget.groupID,
      userIDList: [uid],
    );
    widget.onChanged?.call();
    await _load();
  }

  Future<void> _showMemberActions(GroupMembersInfo member) async {
    final selfId = OpenIM.iMManager.userID;
    final uid = member.userID;
    if (uid == null || uid.isEmpty || uid == selfId) return;
    final selfMember = _members.where((m) => m.userID == selfId).firstOrNull;
    final selfRole = selfMember?.roleLevel ?? 20;
    final isOwner = selfRole == 100;
    final isAdmin = selfRole == 60;
    if (!isOwner && !isAdmin) return;
    if (member.roleLevel == 100) return;

    final targetIsAdmin = member.roleLevel == 60;
    final isMuted = (member.muteEndTime ?? 0) >
        DateTime.now().millisecondsSinceEpoch;

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isOwner)
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: Text(targetIsAdmin ? '取消管理员' : '设为管理员'),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  try {
                    await OpenIM.iMManager.groupManager.setGroupMemberInfo(
                      groupMembersInfo: SetGroupMemberInfo(
                        groupID: widget.groupID,
                        userID: uid,
                        roleLevel: targetIsAdmin ? 20 : 60,
                      ),
                    );
                    widget.onChanged?.call();
                    await _load();
                  } catch (e) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text('操作失败: $e')));
                  }
                },
              ),
            if (isOwner || !targetIsAdmin)
              ListTile(
                leading: Icon(
                  isMuted ? Icons.volume_up_outlined : Icons.volume_off_outlined,
                ),
                title: Text(isMuted ? '管理禁言 / 解除' : '设置禁言'),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  final seconds = await showGroupMuteDurationSheet(
                    context,
                    displayName: _nameOf(member),
                    isMuted: isMuted,
                  );
                  if (seconds == null || !mounted) return;
                  try {
                    await OpenIM.iMManager.groupManager.changeGroupMemberMute(
                      groupID: widget.groupID,
                      userID: uid,
                      seconds: seconds,
                    );
                    widget.onChanged?.call();
                    await _load();
                    if (!mounted) return;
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
                  }
                },
              ),
            if (isOwner)
              ListTile(
                leading: const Icon(Icons.swap_horiz_rounded),
                title: const Text('转让群主'),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  try {
                    await OpenIM.iMManager.groupManager.transferGroupOwner(
                      groupID: widget.groupID,
                      userID: uid,
                    );
                    widget.onChanged?.call();
                    await _load();
                  } catch (e) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text('操作失败: $e')));
                  }
                },
              ),
            if (isOwner || !targetIsAdmin)
              ListTile(
                leading: Icon(
                  Icons.person_remove_outlined,
                  color: ChatThemeData.of(context).dangerColor,
                ),
                title: Text(
                  '移出群聊',
                  style: TextStyle(color: ChatThemeData.of(context).dangerColor),
                ),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _confirmKick(member);
                },
              ),
          ],
        ),
      ),
    );
  }

  static String _nameOf(GroupMembersInfo m) {
    final nick = m.nickname?.trim() ?? '';
    return nick.isNotEmpty ? nick : (m.userID ?? '');
  }

  static String? _roleLabel(int? level) {
    if (level == 100) return '群主';
    if (level == 60) return '管理员';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final selfId = OpenIM.iMManager.userID;
    final filtered = _query.isEmpty
        ? _members
        : _members.where((m) {
            final name = _nameOf(m).toLowerCase();
            final uid = (m.userID ?? '').toLowerCase();
            return name.contains(_query) || uid.contains(_query);
          }).toList();

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_loading) ...[
              const CupertinoActivityIndicator(radius: 7),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                '${widget.title} (${_members.length})',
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
        actions: [
          if (widget.canKick)
            TextButton(
              onPressed: () => setState(() => _kickMode = !_kickMode),
              child: Text(
                _kickMode ? '完成' : '移除',
                style: TextStyle(
                  color: _kickMode ? theme.primaryColor : theme.dangerColor,
                  fontSize: 15,
                ),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: TextField(
              controller: _searchCtrl,
              style: TextStyle(color: theme.primaryTextColor, fontSize: 15),
              decoration: InputDecoration(
                hintText: '搜索群成员',
                hintStyle: TextStyle(color: theme.hintTextColor, fontSize: 15),
                prefixIcon:
                    Icon(Icons.search, size: 18, color: theme.hintTextColor),
                filled: true,
                fillColor: theme.inputFillColor,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: _loading && _members.isEmpty
                ? const SizedBox.shrink()
                : RefreshIndicator(
                    color: theme.primaryColor,
                    onRefresh: _load,
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => ColoredBox(
                        color: theme.surfaceColor,
                        child: Divider(
                          height: 0.5,
                          thickness: 0.5,
                          indent: 68,
                          color: theme.dividerColor,
                        ),
                      ),
                      itemBuilder: (context, index) {
                        final m = filtered[index];
                        final name = _nameOf(m);
                        final role = _roleLabel(m.roleLevel);
                        final muteLabel = formatMuteUntilLabel(m.muteEndTime);
                        final removable = _kickMode &&
                            m.userID != selfId &&
                            m.roleLevel != 100;

                        return InkWell(
                          onTap: _kickMode
                              ? null
                              : () => _showMemberActions(m),
                          child: Container(
                            color: theme.surfaceColor,
                            height: 56,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              children: [
                                WeChatAvatar(
                                  url: m.faceURL,
                                  name: name,
                                  size: 40,
                                  radius: 5,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: theme.primaryTextColor,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                if (muteLabel != null)
                                  Container(
                                    margin: const EdgeInsets.only(right: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.dangerColor
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      muteLabel,
                                      style: TextStyle(
                                        color: theme.dangerColor,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                if (role != null)
                                  Container(
                                    margin: const EdgeInsets.only(right: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (m.roleLevel == 100
                                              ? const Color(0xFFFA9D3B)
                                              : theme.primaryColor)
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      role,
                                      style: TextStyle(
                                        color: m.roleLevel == 100
                                            ? const Color(0xFFFA9D3B)
                                            : theme.primaryColor,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                if (removable)
                                  IconButton(
                                    onPressed: () => _confirmKick(m),
                                    icon: Icon(
                                      Icons.remove_circle_outline_rounded,
                                      color: theme.dangerColor,
                                      size: 22,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
