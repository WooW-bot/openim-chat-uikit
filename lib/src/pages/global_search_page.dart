import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/message_formatter.dart';
import '../widgets/wechat_avatar.dart';

/// Unified global search page across friends, joined groups, and local messages.
class GlobalSearchPage extends StatefulWidget {
  const GlobalSearchPage({
    super.key,
    this.onTapFriend,
    this.onTapGroup,
    this.onTapMessage,
  });

  final ValueChanged<FriendInfo>? onTapFriend;
  final ValueChanged<GroupInfo>? onTapGroup;
  final void Function(String conversationID, Message message)? onTapMessage;

  @override
  State<GlobalSearchPage> createState() => _GlobalSearchPageState();
}

class _GlobalSearchPageState extends State<GlobalSearchPage> {
  final TextEditingController _ctrl = TextEditingController();
  final List<FriendInfo> _friends = [];
  final List<GroupInfo> _groups = [];
  final List<({String conversationID, Message message})> _messages = [];
  bool _searching = false;
  bool _searched = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final keyword = _ctrl.text.trim();
    if (keyword.isEmpty) {
      setState(() {
        _friends.clear();
        _groups.clear();
        _messages.clear();
        _searched = false;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _searched = true;
    });

    try {
      final results = await Future.wait([
        OpenIM.iMManager.friendshipManager.searchFriends(
          keywordList: [keyword],
          isSearchUserID: true,
          isSearchNickname: true,
          isSearchRemark: true,
        ),
        OpenIM.iMManager.groupManager.searchGroups(
          keywordList: [keyword],
          isSearchGroupID: true,
          isSearchGroupName: true,
        ),
        OpenIM.iMManager.messageManager.searchLocalMessages(
          keywordList: [keyword],
          count: 50,
        ),
      ]);
      if (!mounted) return;
      final friendRes = results[0] as List<FriendInfo>;
      final groupRes = results[1] as List<GroupInfo>;
      final msgRes = results[2] as SearchResult;

      final collected = <({String conversationID, Message message})>[];
      for (final item in msgRes.searchResultItems ?? const <SearchResultItems>[]) {
        final cid = item.conversationID ?? '';
        for (final msg in item.messageList ?? const <Message>[]) {
          collected.add((conversationID: cid, message: msg));
        }
      }

      setState(() {
        _friends
          ..clear()
          ..addAll(friendRes);
        _groups
          ..clear()
          ..addAll(groupRes);
        _messages
          ..clear()
          ..addAll(collected);
      });
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final hasAny =
        _friends.isNotEmpty || _groups.isNotEmpty || _messages.isNotEmpty;

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: TextField(
            controller: _ctrl,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            style: TextStyle(color: theme.primaryTextColor, fontSize: 15),
            decoration: InputDecoration(
              hintText: '搜索联系人、群聊或聊天记录',
              hintStyle: TextStyle(color: theme.hintTextColor, fontSize: 15),
              prefixIcon:
                  Icon(Icons.search, size: 18, color: theme.hintTextColor),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(10),
                      child: CupertinoActivityIndicator(radius: 7),
                    )
                  : _ctrl.text.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.clear_rounded,
                            size: 18,
                            color: theme.hintTextColor,
                          ),
                          onPressed: () {
                            _ctrl.clear();
                            _search();
                          },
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
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: ColoredBox(
            color: theme.dividerColor,
            child: const SizedBox(height: 0.5, width: double.infinity),
          ),
        ),
      ),
      body: !_searched
          ? Center(
              child: Text(
                '输入关键词进行全局搜索',
                style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
              ),
            )
          : (!hasAny && !_searching)
              ? Center(
                  child: Text(
                    '未找到相关结果',
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 14,
                    ),
                  ),
                )
              : ListView(
                  children: [
                    if (_friends.isNotEmpty) ...[
                      _sectionHeader(theme, '联系人'),
                      for (final f in _friends) _friendTile(theme, f),
                    ],
                    if (_groups.isNotEmpty) ...[
                      _sectionHeader(theme, '群聊'),
                      for (final g in _groups) _groupTile(theme, g),
                    ],
                    if (_messages.isNotEmpty) ...[
                      _sectionHeader(theme, '聊天记录'),
                      for (final entry in _messages)
                        _messageTile(theme, entry.conversationID, entry.message),
                    ],
                  ],
                ),
    );
  }

  Widget _sectionHeader(ChatThemeData theme, String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Text(
          title,
          style: TextStyle(
            color: theme.secondaryTextColor,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      );

  Widget _friendTile(ChatThemeData theme, FriendInfo f) {
    final name = f.remark?.trim().isNotEmpty == true
        ? f.remark!
        : (f.nickname?.trim().isNotEmpty == true ? f.nickname! : (f.userID ?? ''));
    return Material(
      color: theme.surfaceColor,
      child: ListTile(
        leading: WeChatAvatar(url: f.faceURL, name: name, size: 40, radius: 5),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: widget.onTapFriend != null ? () => widget.onTapFriend!(f) : null,
      ),
    );
  }

  Widget _groupTile(ChatThemeData theme, GroupInfo g) {
    final name = g.groupName?.trim().isNotEmpty == true
        ? g.groupName!
        : g.groupID;
    return Material(
      color: theme.surfaceColor,
      child: ListTile(
        leading: WeChatAvatar(
          url: g.faceURL,
          name: name,
          size: 40,
          radius: 5,
          isGroup: true,
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('${g.memberCount ?? 0} 人'),
        onTap: widget.onTapGroup != null ? () => widget.onTapGroup!(g) : null,
      ),
    );
  }

  Widget _messageTile(ChatThemeData theme, String cid, Message msg) {
    final sender = msg.senderNickname?.trim().isNotEmpty == true
        ? msg.senderNickname!
        : (msg.sendID ?? '');
    return Material(
      color: theme.surfaceColor,
      child: ListTile(
        leading: WeChatAvatar(
          url: msg.senderFaceUrl,
          name: sender,
          size: 40,
          radius: 5,
        ),
        title: Text(sender, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          MessageFormatter.bubbleText(msg),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          MessageFormatter.formatTime(msg.sendTime),
          style: TextStyle(color: theme.hintTextColor, fontSize: 11),
        ),
        onTap: widget.onTapMessage != null
            ? () => widget.onTapMessage!(cid, msg)
            : null,
      ),
    );
  }
}
