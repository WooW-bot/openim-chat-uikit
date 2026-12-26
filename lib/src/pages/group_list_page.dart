import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style joined groups list page.
class GroupListPage extends StatefulWidget {
  const GroupListPage({
    super.key,
    this.title = '群聊',
    this.onTapGroup,
    this.onCreateGroupTap,
  });

  final String title;
  final ValueChanged<GroupInfo>? onTapGroup;
  final VoidCallback? onCreateGroupTap;

  @override
  State<GroupListPage> createState() => _GroupListPageState();
}

class _GroupListPageState extends State<GroupListPage> {
  final List<GroupInfo> _groups = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await OpenIM.iMManager.groupManager.getJoinedGroupList();
      if (!mounted) return;
      _groups
        ..clear()
        ..addAll(list);
    } catch (e) {
      if (!mounted) return;
      _error = e;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_loading) ...[
              const CupertinoActivityIndicator(radius: 7),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                widget.title,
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
          if (widget.onCreateGroupTap != null)
            IconButton(
              onPressed: widget.onCreateGroupTap,
              icon: Icon(
                Icons.add_rounded,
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
      body: _buildBody(theme),
    );
  }

  Widget _buildBody(ChatThemeData theme) {
    if (_loading && _groups.isEmpty) {
      return const SizedBox.shrink();
    }
    if (_error != null && _groups.isEmpty) {
      return Center(
        child: Text(
          '加载失败，下拉重试',
          style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
        ),
      );
    }
    if (_groups.isEmpty) {
      return Center(
        child: Text(
          '暂无群聊',
          style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
        ),
      );
    }

    return RefreshIndicator(
      color: theme.primaryColor,
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _groups.length,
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
          final group = _groups[index];
          final name = group.groupName?.trim().isNotEmpty == true
              ? group.groupName!
              : group.groupID;
          final memberCount = group.memberCount ?? 0;

          return Material(
            color: theme.surfaceColor,
            child: InkWell(
              onTap: () => widget.onTapGroup?.call(group),
              child: SizedBox(
                height: 60,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      WeChatAvatar(
                        url: group.faceURL,
                        name: name,
                        size: 40,
                        radius: 5,
                        isGroup: true,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          memberCount > 0 ? '$name ($memberCount)' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.primaryTextColor,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
