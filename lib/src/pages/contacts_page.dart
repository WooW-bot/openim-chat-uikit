import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/contacts_controller.dart';
import '../theme/chat_theme.dart';
import '../widgets/unread_badge.dart';
import '../widgets/wechat_avatar.dart';
import '../widgets/wechat_icon.dart';

/// WeChat-style contacts page with:
/// - optional search bar and `+` add button
/// - functional entries (`新的朋友` with live badge, `群聊`)
/// - pinyin A–Z grouped friend list with right-side index bar
/// - bottom contact count (`N 位联系人`)
class ContactsPage extends StatefulWidget {
  const ContactsPage({
    super.key,
    required this.controller,
    this.title = '通讯录',
    this.onTapFriend,
    this.onTapNewFriends,
    this.onTapGroupRequests,
    this.onTapGroups,
    this.onAddTap,
    this.onSearchTap,
    this.emptyBuilder,
  });

  final ContactsController controller;
  final String title;
  final ValueChanged<FriendInfo>? onTapFriend;
  final VoidCallback? onTapNewFriends;
  final VoidCallback? onTapGroupRequests;
  final VoidCallback? onTapGroups;
  final VoidCallback? onAddTap;
  final VoidCallback? onSearchTap;
  final WidgetBuilder? emptyBuilder;

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _sectionKeys = {};

  @override
  void initState() {
    super.initState();
    widget.controller.load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _jumpToTag(String tag) {
    final key = _sectionKeys[tag];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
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
        title: ListenableBuilder(
          listenable: widget.controller,
          builder: (_, __) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.controller.isLoading) ...[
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
        ),
        actions: [
          if (widget.onAddTap != null)
            IconButton(
              onPressed: widget.onAddTap,
              icon: Icon(
                Icons.person_add_alt_1_outlined,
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
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final tags = widget.controller.sectionTags;
          final grouped = widget.controller.groupedFriends;
          final totalCount = widget.controller.friends.length;

          if (widget.controller.isLoading && totalCount == 0) {
            return const SizedBox.shrink();
          }

          final rows = <Widget>[
            if (widget.onSearchTap != null) _buildSearchBar(theme),
            if (widget.onTapNewFriends != null ||
                widget.onTapGroupRequests != null ||
                widget.onTapGroups != null)
              _buildEntries(theme),
          ];

          if (totalCount == 0) {
            rows.add(
              widget.emptyBuilder?.call(context) ??
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 64),
                    child: Center(
                      child: Text(
                        '暂无联系人',
                        style: TextStyle(
                          color: theme.secondaryTextColor,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
            );
          } else {
            for (final tag in tags) {
              final key = _sectionKeys.putIfAbsent(tag, () => GlobalKey());
              final items = grouped[tag]!;
              rows.add(
                Container(
                  key: key,
                  height: 26,
                  color: theme.pageBackground,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tag,
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              );
              for (var i = 0; i < items.length; i++) {
                final friend = items[i];
                final name = ContactsController.displayNameOf(friend);
                rows.add(
                  Material(
                    color: theme.surfaceColor,
                    child: InkWell(
                      onTap: () => widget.onTapFriend?.call(friend),
                      child: SizedBox(
                        height: 56,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              WeChatAvatar(
                                url: friend.faceURL,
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
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                if (i < items.length - 1) {
                  rows.add(
                    ColoredBox(
                      color: theme.surfaceColor,
                      child: Divider(
                        height: 0.5,
                        thickness: 0.5,
                        indent: 68,
                        color: theme.dividerColor,
                      ),
                    ),
                  );
                }
              }
            }
            rows.add(
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: Text(
                    '$totalCount 位联系人',
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            );
          }

          return Stack(
            children: [
              RefreshIndicator(
                color: theme.primaryColor,
                onRefresh: widget.controller.load,
                child: ListView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: rows,
                ),
              ),
              if (tags.isNotEmpty)
                Positioned(
                  right: 2,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _IndexBar(
                      tags: tags,
                      color: theme.secondaryTextColor,
                      onSelect: _jumpToTag,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSearchBar(ChatThemeData theme) {
    return ColoredBox(
      color: theme.pageBackground,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: GestureDetector(
          onTap: widget.onSearchTap,
          child: Container(
            height: 36,
            decoration: BoxDecoration(
              color: theme.inputFillColor,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.search, size: 18, color: theme.hintTextColor),
                const SizedBox(width: 6),
                Text(
                  '搜索',
                  style: TextStyle(color: theme.hintTextColor, fontSize: 15),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEntries(ChatThemeData theme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.onTapNewFriends != null)
          ValueListenableBuilder<int>(
            valueListenable: widget.controller.friendApplicationCount,
            builder: (_, count, __) => _entryRow(
              theme: theme,
              color: const Color(0xFFFA9D3B),
              svgIcon: 'contacts_new_friend',
              label: '新的朋友',
              badgeCount: count,
              onTap: widget.onTapNewFriends!,
            ),
          ),
        if (widget.onTapNewFriends != null &&
            (widget.onTapGroupRequests != null || widget.onTapGroups != null))
          ColoredBox(
            color: theme.surfaceColor,
            child: Divider(
              height: 0.5,
              thickness: 0.5,
              indent: 68,
              color: theme.dividerColor,
            ),
          ),
        if (widget.onTapGroupRequests != null)
          _entryRow(
            theme: theme,
            color: const Color(0xFF10AEFF),
            svgIcon: 'contacts_group_notice',
            label: '群通知',
            onTap: widget.onTapGroupRequests!,
          ),
        if (widget.onTapGroupRequests != null && widget.onTapGroups != null)
          ColoredBox(
            color: theme.surfaceColor,
            child: Divider(
              height: 0.5,
              thickness: 0.5,
              indent: 68,
              color: theme.dividerColor,
            ),
          ),
        if (widget.onTapGroups != null)
          _entryRow(
            theme: theme,
            color: theme.primaryColor,
            svgIcon: 'contacts_group',
            label: '群聊',
            onTap: widget.onTapGroups!,
          ),
      ],
    );
  }

  Widget _entryRow({
    required ChatThemeData theme,
    required Color color,
    required String svgIcon,
    required String label,
    int badgeCount = 0,
    required VoidCallback onTap,
  }) {
    return Material(
      color: theme.surfaceColor,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  alignment: Alignment.center,
                  child: WeChatIcon(svgIcon, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (badgeCount > 0) UnreadBadge(count: badgeCount),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IndexBar extends StatelessWidget {
  const _IndexBar({
    required this.tags,
    required this.color,
    required this.onSelect,
  });

  final List<String> tags;
  final Color color;
  final ValueChanged<String> onSelect;

  void _handlePos(Offset localPos, double totalHeight) {
    if (tags.isEmpty || totalHeight <= 0) return;
    final idx = (localPos.dy / (totalHeight / tags.length))
        .floor()
        .clamp(0, tags.length - 1);
    onSelect(tags[idx]);
  }

  @override
  Widget build(BuildContext context) {
    const itemHeight = 16.0;
    final totalHeight = tags.length * itemHeight;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragDown: (d) => _handlePos(d.localPosition, totalHeight),
      onVerticalDragUpdate: (d) => _handlePos(d.localPosition, totalHeight),
      child: SizedBox(
        width: 22,
        height: totalHeight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final tag in tags)
              SizedBox(
                height: itemHeight,
                child: Center(
                  child: Text(
                    tag,
                    style: TextStyle(
                      color: color,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
