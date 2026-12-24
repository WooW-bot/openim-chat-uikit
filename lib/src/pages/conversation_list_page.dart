import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/conversation_controller.dart';
import '../theme/chat_theme.dart';
import '../utils/message_formatter.dart';
import '../widgets/unread_badge.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style conversation list page powered by [ConversationController].
class ConversationListPage extends StatefulWidget {
  const ConversationListPage({
    super.key,
    required this.controller,
    this.title = '消息',
    this.onTapConversation,
    this.emptyBuilder,
  });

  final ConversationController controller;
  final String title;
  final ValueChanged<ConversationInfo>? onTapConversation;
  final WidgetBuilder? emptyBuilder;

  @override
  State<ConversationListPage> createState() => _ConversationListPageState();
}

class _ConversationListPageState extends State<ConversationListPage> {
  @override
  void initState() {
    super.initState();
    widget.controller.load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);

    return Scaffold(
      backgroundColor: theme.surfaceColor,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          widget.title,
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
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final items = widget.controller.conversations;
          if (widget.controller.isLoading && items.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (items.isEmpty) {
            return widget.emptyBuilder?.call(context) ??
                Center(
                  child: Text(
                    '暂无会话',
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 14,
                    ),
                  ),
                );
          }

          return RefreshIndicator(
            color: theme.primaryColor,
            onRefresh: widget.controller.load,
            child: ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => Divider(
                height: 0.5,
                thickness: 0.5,
                indent: 76,
                color: theme.dividerColor,
              ),
              itemBuilder: (context, index) {
                final item = items[index];
                return _ConversationTile(
                  info: item,
                  theme: theme,
                  onTap: () => widget.onTapConversation?.call(item),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.info,
    required this.theme,
    this.onTap,
  });

  final ConversationInfo info;
  final ChatThemeData theme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isPinned = info.isPinned ?? false;
    final isMuted = (info.recvMsgOpt ?? 0) != 0;
    final name = info.showName?.trim().isNotEmpty == true
        ? info.showName!
        : (info.userID ?? info.groupID ?? info.conversationID);

    final preview = MessageFormatter.previewText(info);

    return Material(
      color: isPinned ? theme.pageBackground : theme.surfaceColor,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 72,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    WeChatAvatar(
                      url: info.faceURL,
                      name: name,
                      size: 48,
                      isGroup: info.isGroupChat,
                    ),
                    if (info.unreadCount > 0)
                      Positioned(
                        top: -5,
                        right: -5,
                        child: UnreadBadge(
                          count: info.unreadCount,
                          isMuted: isMuted,
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.primaryTextColor,
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _formatTime(info.latestMsgSendTime),
                            style: TextStyle(
                              color: theme.hintTextColor,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                      if (preview.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                preview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.secondaryTextColor,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            if (isMuted)
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: Icon(
                                  Icons.notifications_off_outlined,
                                  size: 14,
                                  color: theme.hintTextColor,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _formatTime(int? millis) {
    if (millis == null || millis <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    final month = dt.month.toString().padLeft(2, '0');
    final day = dt.day.toString().padLeft(2, '0');
    return '$month/$day';
  }
}
