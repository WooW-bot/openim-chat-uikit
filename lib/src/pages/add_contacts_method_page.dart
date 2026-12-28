import 'package:flutter/material.dart';

import '../theme/chat_theme.dart';

/// Unified "添加" hub page matching `openim-flutter-demo`'s
/// `AddContactsMethodPage` (add friend, create group, join group, optional scan).
class AddContactsMethodPage extends StatelessWidget {
  const AddContactsMethodPage({
    super.key,
    this.title = '添加',
    this.onAddFriendTap,
    this.onCreateGroupTap,
    this.onAddGroupTap,
    this.onMeetingTap,
    this.onScanTap,
  });

  final String title;
  final VoidCallback? onAddFriendTap;
  final VoidCallback? onCreateGroupTap;
  final VoidCallback? onAddGroupTap;
  final VoidCallback? onMeetingTap;
  final VoidCallback? onScanTap;

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final items = <Widget>[
      if (onAddFriendTap != null)
        _MethodRow(
          icon: Icons.person_add_alt_1_outlined,
          title: '添加好友',
          subtitle: '通过 ID 搜索并添加好友',
          onTap: onAddFriendTap!,
        ),
      if (onAddGroupTap != null)
        _MethodRow(
          icon: Icons.group_add_outlined,
          title: '添加群聊',
          subtitle: '输入群 ID 搜索并申请入群',
          onTap: onAddGroupTap!,
        ),
      if (onCreateGroupTap != null)
        _MethodRow(
          icon: Icons.chat_bubble_outline_rounded,
          title: '创建群聊',
          subtitle: '选择好友新建群聊',
          onTap: onCreateGroupTap!,
        ),
      if (onMeetingTap != null)
        _MethodRow(
          icon: Icons.video_call_outlined,
          title: '视频会议',
          subtitle: '发起会议或输入会议号加入',
          onTap: onMeetingTap!,
        ),
      if (onScanTap != null)
        _MethodRow(
          icon: Icons.qr_code_scanner_rounded,
          title: '扫一扫',
          subtitle: '扫描二维码名片或群二维码',
          onTap: onScanTap!,
        ),
    ];

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          title,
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
      body: ListView.separated(
        padding: const EdgeInsets.only(top: 10),
        itemCount: items.length,
        separatorBuilder: (_, __) => ColoredBox(
          color: theme.surfaceColor,
          child: Divider(
            height: 0.5,
            thickness: 0.5,
            indent: 62,
            color: theme.dividerColor,
          ),
        ),
        itemBuilder: (_, index) => items[index],
      ),
    );
  }
}

class _MethodRow extends StatelessWidget {
  const _MethodRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    return Material(
      color: theme.surfaceColor,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 72,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Icon(icon, color: theme.primaryColor, size: 26),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: theme.primaryTextColor,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: theme.secondaryTextColor,
                          fontSize: 12,
                        ),
                      ),
                    ],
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
    );
  }
}
