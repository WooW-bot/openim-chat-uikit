import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// Group profile panel for inspecting a group and joining or opening chat.
class GroupProfilePage extends StatefulWidget {
  const GroupProfilePage({
    super.key,
    required this.groupID,
    this.initialInfo,
    this.onEnterChat,
  });

  final String groupID;
  final GroupInfo? initialInfo;
  final ValueChanged<GroupInfo>? onEnterChat;

  @override
  State<GroupProfilePage> createState() => _GroupProfilePageState();
}

class _GroupProfilePageState extends State<GroupProfilePage> {
  GroupInfo? _info;
  bool _joined = false;
  bool _loading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _info = widget.initialInfo;
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        OpenIM.iMManager.groupManager.getGroupsInfo(groupIDList: [widget.groupID]),
        OpenIM.iMManager.groupManager.isJoinedGroup(groupID: widget.groupID),
      ]);
      if (!mounted) return;
      final list = results[0] as List<GroupInfo>;
      final joined = results[1] as bool;
      setState(() {
        if (list.isNotEmpty) _info = list.first;
        _joined = joined;
      });
    } catch (_) {} finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _applyJoin() async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('申请加入群聊'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入验证信息（选填）'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, ctrl.text.trim()),
            child: Text(
              '发送',
              style: TextStyle(color: ChatThemeData.of(context).primaryColor),
            ),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null) return;

    setState(() => _submitting = true);
    try {
      await OpenIM.iMManager.groupManager.joinGroup(
        groupID: widget.groupID,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('入群申请已发送')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('申请失败: $e')),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final info = _info;
    final name = info?.groupName?.trim().isNotEmpty == true
        ? info!.groupName!
        : widget.groupID;
    final notice = info?.notification?.trim() ?? '';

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
            Text(
              '群资料',
              style: TextStyle(
                color: theme.primaryTextColor,
                fontSize: 17,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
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
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                WeChatAvatar(
                  url: info?.faceURL,
                  name: name,
                  size: 56,
                  radius: 6,
                  isGroup: true,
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
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '群ID: ${widget.groupID} · ${info?.memberCount ?? 0} 人',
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
          if (notice.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              color: theme.surfaceColor,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '群公告',
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    notice,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: 46,
              child: ElevatedButton(
                onPressed: _submitting
                    ? null
                    : _joined
                        ? () {
                            if (info != null) {
                              widget.onEnterChat?.call(info);
                            }
                          }
                        : _applyJoin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primaryColor,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: _submitting
                    ? const CupertinoActivityIndicator(color: Colors.white)
                    : Text(
                        _joined ? '发消息' : '申请加入群聊',
                        style: const TextStyle(fontSize: 16),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
