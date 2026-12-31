import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/conversation_controller.dart';
import '../theme/chat_theme.dart';
import '../utils/message_formatter.dart';
import '../widgets/unread_badge.dart';
import '../widgets/wechat_action_sheet.dart';
import '../widgets/wechat_avatar.dart';
import '../widgets/wechat_icon.dart';

/// WeChat-style conversation list page with live search and swipe actions
/// (`置顶/取消置顶`, `标为已读`, `删除`).
class ConversationListPage extends StatefulWidget {
  const ConversationListPage({
    super.key,
    required this.controller,
    this.title = '消息',
    this.showSearchBar = true,
    this.onTapConversation,
    this.onSearchTap,
    this.onCreateGroupTap,
    this.onAddFriendTap,
    this.onAddGroupTap,
    this.onMeetingTap,
    this.onVoiceRoomTap,
    this.onCourseTap,
    this.onScanTap,
    this.statusBannerText,
    this.statusBannerIsError = true,
    this.onTapStatusBanner,
    this.autoLoad = true,
    this.liveGroupRooms = const {},
    this.liveGroupRoomCounts = const {},
    this.onTapLiveGroupRoom,
    this.emptyBuilder,
  });

  final ConversationController controller;
  final String title;
  final bool showSearchBar;
  final ValueChanged<ConversationInfo>? onTapConversation;
  /// When provided, tapping the search bar opens a custom/global search page
  /// instead of filtering conversations inline.
  final VoidCallback? onSearchTap;
  final VoidCallback? onCreateGroupTap;
  final VoidCallback? onAddFriendTap;
  final VoidCallback? onAddGroupTap;
  final VoidCallback? onMeetingTap;
  final VoidCallback? onVoiceRoomTap;
  final VoidCallback? onCourseTap;
  final VoidCallback? onScanTap;
  /// Optional top connection status banner (e.g. "正在连接…" / "当前网络不可用").
  final String? statusBannerText;
  /// When `false`, renders [statusBannerText] with calm neutral styling
  /// instead of the red error bar.
  final bool statusBannerIsError;
  /// Optional callback invoked when the user taps the status banner.
  final VoidCallback? onTapStatusBanner;
  /// Whether to trigger [controller.load] automatically in `initState`.
  final bool autoLoad;
  /// Map of `groupID` to active room kind (`'voice_room'` or `'meeting'`).
  final Map<String, String> liveGroupRooms;
  /// Map of `groupID` to active room participant count.
  final Map<String, int> liveGroupRoomCounts;
  /// Invoked when the user taps the quick-join pill on a group row.
  final void Function(ConversationInfo info, String kind)? onTapLiveGroupRoom;
  final WidgetBuilder? emptyBuilder;

  @override
  State<ConversationListPage> createState() => _ConversationListPageState();
}

class _ConversationListPageState extends State<ConversationListPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String? _openSwipeId;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
    if (widget.autoLoad) {
      widget.controller.load();
    }
  }

  void _onSearchChanged() {
    final next = _searchCtrl.text.trim().toLowerCase();
    if (next != _query) {
      setState(() => _query = next);
    }
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  List<ConversationInfo> _filter(List<ConversationInfo> all) {
    if (_query.isEmpty) return all;
    return all.where((info) {
      final name = (info.showName ?? '').toLowerCase();
      final uid = (info.userID ?? '').toLowerCase();
      final gid = (info.groupID ?? '').toLowerCase();
      final preview = MessageFormatter.previewText(info).toLowerCase();
      return name.contains(_query) ||
          uid.contains(_query) ||
          gid.contains(_query) ||
          preview.contains(_query);
    }).toList();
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
        title: ListenableBuilder(
          listenable: widget.controller,
          builder: (_, __) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.controller.isLoading &&
                  widget.controller.conversations.isEmpty) ...[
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
          if (widget.onCreateGroupTap != null ||
              widget.onAddFriendTap != null ||
              widget.onAddGroupTap != null ||
              widget.onMeetingTap != null ||
              widget.onVoiceRoomTap != null ||
              widget.onCourseTap != null ||
              widget.onScanTap != null)
            PopupMenuButton<String>(
              color: const Color(0xFF4C4C4C),
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              offset: const Offset(-6, 46),
              icon: WeChatIcon(
                'input_add',
                color: theme.primaryTextColor,
                size: 24,
              ),
              onSelected: (value) async {
                switch (value) {
                  case 'group':
                    widget.onCreateGroupTap?.call();
                    break;
                  case 'add_contact':
                    final action = await showWeChatActionSheet<String>(
                      context: context,
                      items: const [
                        WeChatActionSheetItem(label: '添加好友', value: 'friend'),
                        WeChatActionSheetItem(
                          label: '添加群聊',
                          value: 'join_group',
                        ),
                      ],
                    );
                    if (action == 'friend') {
                      widget.onAddFriendTap?.call();
                    } else if (action == 'join_group') {
                      widget.onAddGroupTap?.call();
                    }
                    break;
                  case 'friend':
                    widget.onAddFriendTap?.call();
                    break;
                  case 'join_group':
                    widget.onAddGroupTap?.call();
                    break;
                  case 'meeting':
                    widget.onMeetingTap?.call();
                    break;
                  case 'voice_room':
                    widget.onVoiceRoomTap?.call();
                    break;
                  case 'course':
                    widget.onCourseTap?.call();
                    break;
                  case 'scan':
                    widget.onScanTap?.call();
                    break;
                }
              },
              itemBuilder: (_) => [
                if (widget.onCreateGroupTap != null)
                  const PopupMenuItem<String>(
                    value: 'group',
                    child: Row(
                      children: [
                        WeChatIcon(
                          'menu_chat',
                          color: Colors.white,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Text(
                          '创建群聊',
                          style: TextStyle(color: Colors.white, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                if (widget.onAddFriendTap != null &&
                    widget.onAddGroupTap != null)
                  const PopupMenuItem<String>(
                    value: 'add_contact',
                    child: Row(
                      children: [
                        WeChatIcon(
                          'menu_add_friend',
                          color: Colors.white,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Text(
                          '添加好友/群',
                          style: TextStyle(color: Colors.white, fontSize: 15),
                        ),
                      ],
                    ),
                  )
                else if (widget.onAddFriendTap != null)
                  const PopupMenuItem<String>(
                    value: 'friend',
                    child: Row(
                      children: [
                        WeChatIcon(
                          'menu_add_friend',
                          color: Colors.white,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Text(
                          '添加好友',
                          style: TextStyle(color: Colors.white, fontSize: 15),
                        ),
                      ],
                    ),
                  )
                else if (widget.onAddGroupTap != null)
                  const PopupMenuItem<String>(
                    value: 'join_group',
                    child: Row(
                      children: [
                        WeChatIcon(
                          'menu_group_chat',
                          color: Colors.white,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Text(
                          '添加群聊',
                          style: TextStyle(color: Colors.white, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                if (widget.onMeetingTap != null)
                  const PopupMenuItem<String>(
                    value: 'meeting',
                    child: Row(
                      children: [
                        WeChatIcon(
                          'menu_meeting',
                          color: Colors.white,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Text(
                          '视频会议',
                          style: TextStyle(color: Colors.white, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                if (widget.onVoiceRoomTap != null)
                  const PopupMenuItem<String>(
                    value: 'voice_room',
                    child: Row(
                      children: [
                        Icon(
                          Icons.spatial_audio_off_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Text(
                          '语音房',
                          style: TextStyle(color: Colors.white, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                if (widget.onCourseTap != null)
                  const PopupMenuItem<String>(
                    value: 'course',
                    child: Row(
                      children: [
                        Icon(
                          Icons.school_outlined,
                          color: Colors.white,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Text(
                          '音视频',
                          style: TextStyle(color: Colors.white, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                if (widget.onScanTap != null)
                  const PopupMenuItem<String>(
                    value: 'scan',
                    child: Row(
                      children: [
                        WeChatIcon(
                          'menu_scan',
                          color: Colors.white,
                          size: 20,
                        ),
                        SizedBox(width: 12),
                        Text(
                          '扫一扫',
                          style: TextStyle(color: Colors.white, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
              ],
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
          if (widget.showSearchBar) _buildSearchBar(theme),
          if (widget.statusBannerText != null &&
              widget.statusBannerText!.isNotEmpty)
            GestureDetector(
              onTap: widget.onTapStatusBanner,
              behavior: HitTestBehavior.opaque,
              child: Container(
                width: double.infinity,
                color: widget.statusBannerIsError
                    ? theme.dangerColor.withValues(alpha: 0.12)
                    : theme.surfaceColor,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                child: Row(
                  children: [
                    if (widget.statusBannerIsError)
                      Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: theme.dangerColor,
                      )
                    else
                      CupertinoActivityIndicator(
                        radius: 7,
                        color: theme.secondaryTextColor,
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.statusBannerText!,
                        style: TextStyle(
                          color: widget.statusBannerIsError
                              ? theme.dangerColor
                              : theme.secondaryTextColor,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (widget.statusBannerIsError &&
                        widget.onTapStatusBanner != null)
                      Icon(
                        Icons.refresh_rounded,
                        size: 16,
                        color: theme.dangerColor,
                      ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final all = widget.controller.conversations;
                if (widget.controller.isLoading && all.isEmpty) {
                  return const SizedBox.shrink();
                }

                final items = _filter(all);
                if (items.isEmpty) {
                  if (_query.isNotEmpty) {
                    return Center(
                      child: Text(
                        '没有匹配的会话',
                        style: TextStyle(
                          color: theme.secondaryTextColor,
                          fontSize: 14,
                        ),
                      ),
                    );
                  }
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
                      final isOpen = _openSwipeId == item.conversationID;
                      final liveKind = item.isGroupChat && item.groupID != null
                          ? widget.liveGroupRooms[item.groupID!]
                          : null;
                      final liveCount = item.isGroupChat && item.groupID != null
                          ? (widget.liveGroupRoomCounts[item.groupID!] ?? 0)
                          : 0;
                      return _SwipeableConversationTile(
                        key: ValueKey(item.conversationID),
                        info: item,
                        theme: theme,
                        isOpen: isOpen,
                        liveRoomKind: liveKind,
                        liveRoomCount: liveCount,
                        onTapLiveRoom: liveKind != null &&
                                widget.onTapLiveGroupRoom != null
                            ? () {
                                if (_openSwipeId != null) {
                                  setState(() => _openSwipeId = null);
                                  return;
                                }
                                widget.onTapLiveGroupRoom!(item, liveKind);
                              }
                            : null,
                        onOpenChanged: (open) {
                          setState(() {
                            _openSwipeId = open ? item.conversationID : null;
                          });
                        },
                        onTap: () {
                          if (_openSwipeId != null) {
                            setState(() => _openSwipeId = null);
                            return;
                          }
                          widget.onTapConversation?.call(item);
                        },
                        onTogglePin: () {
                          setState(() => _openSwipeId = null);
                          widget.controller.togglePin(item);
                        },
                        onMarkRead: () {
                          setState(() => _openSwipeId = null);
                          widget.controller.markRead(item.conversationID);
                        },
                        onDelete: () {
                          setState(() => _openSwipeId = null);
                          widget.controller
                              .deleteConversation(item.conversationID);
                        },
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(ChatThemeData theme) {
    if (widget.onSearchTap != null) {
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

    return ColoredBox(
      color: theme.pageBackground,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: TextField(
          controller: _searchCtrl,
          style: TextStyle(color: theme.primaryTextColor, fontSize: 15),
          decoration: InputDecoration(
            hintText: '搜索',
            hintStyle: TextStyle(color: theme.hintTextColor, fontSize: 15),
            prefixIcon:
                Icon(Icons.search, size: 18, color: theme.hintTextColor),
            suffixIcon: _query.isNotEmpty
                ? IconButton(
                    icon: Icon(
                      Icons.clear_rounded,
                      size: 18,
                      color: theme.hintTextColor,
                    ),
                    onPressed: _searchCtrl.clear,
                  )
                : null,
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
    );
  }
}

class _SwipeableConversationTile extends StatefulWidget {
  const _SwipeableConversationTile({
    super.key,
    required this.info,
    required this.theme,
    required this.isOpen,
    required this.onOpenChanged,
    required this.onTap,
    required this.onTogglePin,
    required this.onMarkRead,
    required this.onDelete,
    this.liveRoomKind,
    this.liveRoomCount = 0,
    this.onTapLiveRoom,
  });

  final ConversationInfo info;
  final ChatThemeData theme;
  final bool isOpen;
  final ValueChanged<bool> onOpenChanged;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;
  final VoidCallback onMarkRead;
  final VoidCallback onDelete;
  final String? liveRoomKind;
  final int liveRoomCount;
  final VoidCallback? onTapLiveRoom;

  @override
  State<_SwipeableConversationTile> createState() =>
      _SwipeableConversationTileState();
}

class _SwipeableConversationTileState
    extends State<_SwipeableConversationTile> {
  double _dragOffset = 0;

  double get _actionsWidth {
    final hasRead = widget.info.unreadCount > 0;
    return hasRead ? 220 : 150;
  }

  @override
  void didUpdateWidget(covariant _SwipeableConversationTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isOpen && _dragOffset != 0) {
      _dragOffset = 0;
    } else if (widget.isOpen && _dragOffset != -_actionsWidth) {
      _dragOffset = -_actionsWidth;
    }
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    final next = (_dragOffset + details.delta.dx).clamp(-_actionsWidth, 0.0);
    if (next != _dragOffset) {
      setState(() => _dragOffset = next);
    }
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final shouldOpen = velocity < -200 ||
        (velocity <= 200 && _dragOffset.abs() > _actionsWidth * 0.4);
    setState(() => _dragOffset = shouldOpen ? -_actionsWidth : 0);
    widget.onOpenChanged(shouldOpen);
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final isPinned = info.isPinned ?? false;
    final hasUnread = info.unreadCount > 0;

    return SizedBox(
      height: 72,
      child: Stack(
        children: [
          Positioned.fill(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _actionButton(
                  width: 75,
                  color: const Color(0xFF9E9E9E),
                  label: isPinned ? '取消置顶' : '置顶',
                  onTap: widget.onTogglePin,
                ),
                if (hasUnread)
                  _actionButton(
                    width: 70,
                    color: widget.theme.primaryColor,
                    label: '已读',
                    onTap: widget.onMarkRead,
                  ),
                _actionButton(
                  width: 75,
                  color: widget.theme.dangerColor,
                  label: '删除',
                  onTap: widget.onDelete,
                ),
              ],
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            left: _dragOffset,
            right: -_dragOffset,
            top: 0,
            bottom: 0,
            child: GestureDetector(
              onHorizontalDragUpdate: _onHorizontalDragUpdate,
              onHorizontalDragEnd: _onHorizontalDragEnd,
              child: _ConversationTile(
                info: info,
                theme: widget.theme,
                onTap: widget.onTap,
                liveRoomKind: widget.liveRoomKind,
                liveRoomCount: widget.liveRoomCount,
                onTapLiveRoom: widget.onTapLiveRoom,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton({
    required double width,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        height: 72,
        color: color,
        alignment: Alignment.center,
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.info,
    required this.theme,
    this.onTap,
    this.liveRoomKind,
    this.liveRoomCount = 0,
    this.onTapLiveRoom,
  });

  final ConversationInfo info;
  final ChatThemeData theme;
  final VoidCallback? onTap;
  final String? liveRoomKind;
  final int liveRoomCount;
  final VoidCallback? onTapLiveRoom;

  @override
  Widget build(BuildContext context) {
    final isPinned = info.isPinned ?? false;
    final isMuted = (info.recvMsgOpt ?? 0) != 0;
    final name = info.showName?.trim().isNotEmpty == true
        ? info.showName!
        : (info.userID ?? info.groupID ?? info.conversationID);
    final preview = MessageFormatter.previewText(info);
    final hasDraft = MessageFormatter.parseDraftText(info.draftText).trim().isNotEmpty;
    String? highlightPrefix;
    if (hasDraft) {
      highlightPrefix = '[草稿] ';
    } else if (info.isGroupChat && info.unreadCount > 0) {
      final atType = info.groupAtType ?? GroupAtType.atNormal;
      if (atType == GroupAtType.atMe || atType == GroupAtType.atAllAtMe) {
        highlightPrefix = '[有人@我] ';
      } else if (atType == GroupAtType.atAll) {
        highlightPrefix = '[@所有人] ';
      }
    }
    final displayBody =
        hasDraft && preview.startsWith('[草稿] ') ? preview.substring(5) : preview;
    final mutedPrefix = (!hasDraft && isMuted && info.unreadCount > 0)
        ? '[${info.unreadCount > 99 ? '99+' : info.unreadCount}条] '
        : '';
    final latestMsg = info.latestMsg;
    final isSelfLatest = !hasDraft &&
        latestMsg != null &&
        latestMsg.sendID != null &&
        latestMsg.sendID == OpenIM.iMManager.userID;
    final latestStatus = isSelfLatest ? latestMsg.status : null;
    final displayTime = (hasDraft && (info.draftTextTime ?? 0) > (info.latestMsgSendTime ?? 0))
        ? info.draftTextTime
        : info.latestMsgSendTime;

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
                            child: Row(
                              children: [
                                if (info.isPrivateChat == true) ...[
                                  const Icon(
                                    Icons.local_fire_department_rounded,
                                    size: 14,
                                    color: Color(0xFFFA9D3B),
                                  ),
                                  const SizedBox(width: 3),
                                ],
                                Flexible(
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
                                if (liveRoomKind != null) ...[
                                  const SizedBox(width: 6),
                                  _LiveGroupRoomBadge(
                                    kind: liveRoomKind!,
                                    participantCount: liveRoomCount,
                                    onTap: onTapLiveRoom,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            MessageFormatter.formatTime(displayTime),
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
                            if (latestStatus == MessageStatus.failed)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Icon(
                                  Icons.error,
                                  size: 14,
                                  color: theme.dangerColor,
                                ),
                              )
                            else if (latestStatus == MessageStatus.sending)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: SizedBox(
                                  width: 11,
                                  height: 11,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.6,
                                    color: theme.secondaryTextColor,
                                  ),
                                ),
                              ),
                            Expanded(
                              child: (highlightPrefix != null || mutedPrefix.isNotEmpty)
                                  ? Text.rich(
                                      TextSpan(
                                        children: [
                                          if (highlightPrefix != null)
                                            TextSpan(
                                              text: highlightPrefix,
                                              style: TextStyle(
                                                color: theme.dangerColor,
                                                fontSize: 13,
                                              ),
                                            ),
                                          if (mutedPrefix.isNotEmpty)
                                            TextSpan(
                                              text: mutedPrefix,
                                              style: TextStyle(
                                                color: theme.secondaryTextColor,
                                                fontSize: 13,
                                              ),
                                            ),
                                          TextSpan(
                                            text: displayBody,
                                            style: TextStyle(
                                              color: theme.secondaryTextColor,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  : Text(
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
                                child: WeChatIcon(
                                  'conv_muted',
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
}

class _LiveGroupRoomBadge extends StatelessWidget {
  const _LiveGroupRoomBadge({
    required this.kind,
    this.participantCount = 0,
    this.onTap,
  });

  final String kind;
  final int participantCount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isVoice = kind == 'voice_room';
    final baseLabel = isVoice ? '语音房' : '会议中';
    final label = participantCount > 0 ? '$baseLabel $participantCount' : baseLabel;
    final color = isVoice ? const Color(0xFF07C160) : const Color(0xFF10AEFF);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isVoice
                  ? Icons.spatial_audio_off_rounded
                  : Icons.videocam_rounded,
              size: 12,
              color: color,
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
