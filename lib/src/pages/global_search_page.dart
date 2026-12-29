import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/message_formatter.dart';
import '../widgets/wechat_avatar.dart';

/// Unified global search page modeled after OpenIM Demo's categorized tabs:
/// 全部 / 联系人 / 群聊 / 聊天记录 / 文件.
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
  static const Duration _debounceDuration = Duration(milliseconds: 250);
  static const int _pageCount = 30;
  static const List<String> _tabs = ['全部', '联系人', '群聊', '聊天记录', '文件'];

  final TextEditingController _ctrl = TextEditingController();
  final List<FriendInfo> _friends = [];
  final List<GroupInfo> _groups = [];
  final List<({String conversationID, Message message})> _messages = [];
  final List<({String conversationID, Message message})> _files = [];

  Timer? _debounce;
  int _tabIndex = 0;
  bool _searching = false;
  bool _searched = false;
  int _requestToken = 0;
  String _lastKeyword = '';
  String? _errorMessage;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String _) {
    setState(() {}); // refresh clear button
    _debounce?.cancel();
    final key = _ctrl.text.trim();
    if (key.isEmpty) {
      _clearResults();
      return;
    }
    _debounce = Timer(_debounceDuration, () {
      if (!mounted) return;
      _search();
    });
  }

  void _clearResults() {
    _requestToken++;
    setState(() {
      _friends.clear();
      _groups.clear();
      _messages.clear();
      _files.clear();
      _lastKeyword = '';
      _searched = false;
      _searching = false;
      _errorMessage = null;
    });
  }

  Future<void> _search() async {
    final keyword = _ctrl.text.trim();
    if (keyword.isEmpty) {
      _clearResults();
      return;
    }

    final token = ++_requestToken;
    setState(() {
      _searching = true;
      _searched = true;
      _errorMessage = null;
    });

    var failures = 0;
    Future<T> runSafe<T>(String label, Future<T> future, T fallback) async {
      try {
        return await future;
      } catch (e) {
        failures++;
        debugPrint('GlobalSearchPage.$label failed: $e');
        return fallback;
      }
    }

    try {
      final results = await Future.wait([
        runSafe(
          'searchFriends',
          OpenIM.iMManager.friendshipManager.searchFriends(
            keywordList: [keyword],
            isSearchUserID: true,
            isSearchNickname: true,
            isSearchRemark: true,
          ),
          <FriendInfo>[],
        ),
        runSafe(
          'searchGroups',
          OpenIM.iMManager.groupManager.searchGroups(
            keywordList: [keyword],
            isSearchGroupID: true,
            isSearchGroupName: true,
          ),
          <GroupInfo>[],
        ),
        runSafe(
          'searchTextMessages',
          OpenIM.iMManager.messageManager.searchLocalMessages(
            keywordList: [keyword],
            messageTypeList: [
              MessageType.text,
              MessageType.atText,
              MessageType.quote,
              MessageType.merger,
              MessageType.card,
              MessageType.location,
              MessageType.custom,
            ],
            count: _pageCount,
          ),
          SearchResult(),
        ),
        runSafe(
          'searchFileMessages',
          OpenIM.iMManager.messageManager.searchLocalMessages(
            keywordList: [keyword],
            messageTypeList: [MessageType.file],
            count: _pageCount,
          ),
          SearchResult(),
        ),
      ]);
      if (!mounted || token != _requestToken) return;

      final lowerKw = keyword.toLowerCase();
      final friendRes = results[0] as List<FriendInfo>;
      final groupRes = results[1] as List<GroupInfo>;
      final textRes = results[2] as SearchResult;
      final fileRes = results[3] as SearchResult;

      final collectedMessages = <({String conversationID, Message message})>[];
      for (final item
          in textRes.searchResultItems ?? const <SearchResultItems>[]) {
        final cid = item.conversationID ?? '';
        for (final msg in item.messageList ?? const <Message>[]) {
          final ct = msg.contentType ?? 0;
          if (ct == MessageType.revokeMessageNotification || ct >= 1000) {
            continue;
          }
          if (!_matchesKeywordByType(msg, lowerKw)) continue;
          collectedMessages.add((conversationID: cid, message: msg));
        }
      }

      final collectedFiles = <({String conversationID, Message message})>[];
      for (final item
          in fileRes.searchResultItems ?? const <SearchResultItems>[]) {
        final cid = item.conversationID ?? '';
        for (final msg in item.messageList ?? const <Message>[]) {
          if (msg.contentType != MessageType.file) continue;
          if (!_matchesKeywordByType(msg, lowerKw)) continue;
          collectedFiles.add((conversationID: cid, message: msg));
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
          ..addAll(collectedMessages);
        _files
          ..clear()
          ..addAll(collectedFiles);
        _lastKeyword = keyword;
        _errorMessage = failures == 4 ? '搜索失败，请重试' : null;
      });
    } finally {
      if (mounted && token == _requestToken) {
        setState(() => _searching = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);

    return Scaffold(
      backgroundColor: theme.pageBackground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(theme),
            _buildTabs(theme),
            Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
            Expanded(child: _buildBody(theme)),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(ChatThemeData theme) {
    return Container(
      color: theme.surfaceColor,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                color: theme.pageBackground,
                borderRadius: BorderRadius.circular(6),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Icon(Icons.search, size: 18, color: theme.hintTextColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: _onQueryChanged,
                      onSubmitted: (_) {
                        _debounce?.cancel();
                        _search();
                      },
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 15,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: '搜索联系人、群聊或聊天记录',
                        hintStyle: TextStyle(
                          color: theme.hintTextColor,
                          fontSize: 15,
                        ),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  if (_searching)
                    const Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: CupertinoActivityIndicator(radius: 7),
                    )
                  else if (_ctrl.text.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        _ctrl.clear();
                        _debounce?.cancel();
                        _clearResults();
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.cancel_rounded,
                          size: 17,
                          color: theme.hintTextColor,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: theme.primaryColor,
              minimumSize: const Size(52, 36),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: const TextStyle(fontSize: 16),
            ),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }

  Widget _buildTabs(ChatThemeData theme) {
    return Container(
      color: theme.surfaceColor,
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: List.generate(_tabs.length, (i) {
          final selected = _tabIndex == i;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _tabIndex = i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _tabs[i],
                    style: TextStyle(
                      color: selected
                          ? theme.primaryColor
                          : theme.secondaryTextColor,
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    width: 20,
                    height: 2,
                    decoration: BoxDecoration(
                      color: selected ? theme.primaryColor : Colors.transparent,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildBody(ChatThemeData theme) {
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _errorMessage!,
              style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _search,
              style: TextButton.styleFrom(foregroundColor: theme.primaryColor),
              child: const Text('重新搜索'),
            ),
          ],
        ),
      );
    }

    if (!_searched) {
      return Center(
        child: Text(
          '输入关键词搜索联系人、群聊、聊天记录或文件',
          style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
        ),
      );
    }

    final showContacts = _tabIndex == 0 || _tabIndex == 1;
    final showGroups = _tabIndex == 0 || _tabIndex == 2;
    final showMessages = _tabIndex == 0 || _tabIndex == 3;
    final showFiles = _tabIndex == 0 || _tabIndex == 4;

    final hasVisible = (showContacts && _friends.isNotEmpty) ||
        (showGroups && _groups.isNotEmpty) ||
        (showMessages && _messages.isNotEmpty) ||
        (showFiles && _files.isNotEmpty);

    if (_searching && !hasVisible) {
      return const Center(child: CupertinoActivityIndicator());
    }

    if (!hasVisible) {
      return Center(
        child: Text(
          '未找到相关结果',
          style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(top: 10, bottom: 24),
      children: [
        if (showContacts && _friends.isNotEmpty)
          _buildSection(
            theme: theme,
            title: '联系人',
            children: _friends.map((f) => _friendTile(theme, f)).toList(),
          ),
        if (showGroups && _groups.isNotEmpty)
          _buildSection(
            theme: theme,
            title: '群聊',
            children: _groups.map((g) => _groupTile(theme, g)).toList(),
          ),
        if (showMessages && _messages.isNotEmpty)
          _buildSection(
            theme: theme,
            title: '聊天记录',
            children: _messages
                .map((e) => _messageTile(theme, e.conversationID, e.message))
                .toList(),
          ),
        if (showFiles && _files.isNotEmpty)
          _buildSection(
            theme: theme,
            title: '文件',
            children: _files
                .map((e) => _fileTile(theme, e.conversationID, e.message))
                .toList(),
          ),
      ],
    );
  }

  Widget _buildSection({
    required ChatThemeData theme,
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      color: theme.surfaceColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              title,
              style: TextStyle(
                color: theme.secondaryTextColor,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 0.5,
                thickness: 0.5,
                indent: 68,
                color: theme.dividerColor,
              ),
            children[i],
          ],
        ],
      ),
    );
  }

  Widget _friendTile(ChatThemeData theme, FriendInfo f) {
    final name = f.remark?.trim().isNotEmpty == true
        ? f.remark!
        : (f.nickname?.trim().isNotEmpty == true ? f.nickname! : (f.userID ?? ''));
    final hasNickname = f.remark?.trim().isNotEmpty == true &&
        f.nickname?.trim().isNotEmpty == true &&
        f.remark != f.nickname;
    return InkWell(
      onTap: widget.onTapFriend != null ? () => widget.onTapFriend!(f) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            WeChatAvatar(url: f.faceURL, name: name, size: 40, radius: 5),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _HighlightedText(
                    text: name,
                    keyword: _lastKeyword,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 15,
                    ),
                    highlightColor: theme.primaryColor,
                  ),
                  if (hasNickname) ...[
                    const SizedBox(height: 2),
                    _HighlightedText(
                      text: '昵称：${f.nickname!}',
                      keyword: _lastKeyword,
                      style: TextStyle(
                        color: theme.secondaryTextColor,
                        fontSize: 12,
                      ),
                      highlightColor: theme.primaryColor,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _groupTile(ChatThemeData theme, GroupInfo g) {
    final name = g.groupName?.trim().isNotEmpty == true
        ? g.groupName!
        : g.groupID;
    return InkWell(
      onTap: widget.onTapGroup != null ? () => widget.onTapGroup!(g) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            WeChatAvatar(
              url: g.faceURL,
              name: name,
              size: 40,
              radius: 5,
              isGroup: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _HighlightedText(
                    text: name,
                    keyword: _lastKeyword,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 15,
                    ),
                    highlightColor: theme.primaryColor,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${g.memberCount ?? 0} 人',
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 12,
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

  Widget _messageTile(ChatThemeData theme, String cid, Message msg) {
    final sender = msg.senderNickname?.trim().isNotEmpty == true
        ? msg.senderNickname!
        : (msg.sendID ?? '');
    return InkWell(
      onTap: widget.onTapMessage != null
          ? () => widget.onTapMessage!(cid, msg)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            WeChatAvatar(
              url: msg.senderFaceUrl,
              name: sender,
              size: 40,
              radius: 5,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          sender,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.secondaryTextColor,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Text(
                        MessageFormatter.formatTime(
                          msg.sendTime,
                          showTimeForOlder: true,
                        ),
                        style: TextStyle(
                          color: theme.hintTextColor,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  _HighlightedText(
                    text: _displaySnippet(msg, _lastKeyword),
                    keyword: _lastKeyword,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 15,
                    ),
                    highlightColor: theme.primaryColor,
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fileTile(ChatThemeData theme, String cid, Message msg) {
    final sender = msg.senderNickname?.trim().isNotEmpty == true
        ? msg.senderNickname!
        : (msg.sendID ?? '');
    final fileName = msg.fileElem?.fileName ?? '[文件]';
    return InkWell(
      onTap: widget.onTapMessage != null
          ? () => widget.onTapMessage!(cid, msg)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.pageBackground,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Icon(
                Icons.insert_drive_file_rounded,
                color: theme.primaryColor,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _HighlightedText(
                    text: fileName,
                    keyword: _lastKeyword,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 15,
                    ),
                    highlightColor: theme.primaryColor,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          sender,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.secondaryTextColor,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Text(
                        MessageFormatter.formatTime(
                          msg.sendTime,
                          showTimeForOlder: true,
                        ),
                        style: TextStyle(
                          color: theme.hintTextColor,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static bool _matchesKeywordByType(Message msg, String lowerKw) {
    bool hit(String? s) => s != null && s.toLowerCase().contains(lowerKw);

    switch (msg.contentType) {
      case MessageType.text:
        return hit(msg.textElem?.content);
      case MessageType.atText:
        return hit(msg.atTextElem?.text);
      case MessageType.file:
        return hit(msg.fileElem?.fileName);
      case MessageType.merger:
        if (hit(msg.mergeElem?.title)) return true;
        final multi = msg.mergeElem?.multiMessage;
        if (multi != null) {
          for (final sub in multi) {
            if (_matchesKeywordByType(sub, lowerKw)) return true;
          }
        }
        return false;
      case MessageType.card:
        return hit(msg.cardElem?.nickname) || hit(msg.cardElem?.userID);
      case MessageType.location:
        return hit(msg.locationElem?.description);
      case MessageType.custom:
        return hit(msg.customElem?.description);
      case MessageType.quote:
        if (hit(msg.quoteElem?.text)) return true;
        final quoted = msg.quoteElem?.quoteMessage;
        return quoted != null && _matchesKeywordByType(quoted, lowerKw);
      case MessageType.picture:
      case MessageType.voice:
      case MessageType.video:
        return false;
      default:
        return false;
    }
  }

  static String _displaySnippet(Message msg, String keyword) {
    switch (msg.contentType) {
      case MessageType.file:
        return msg.fileElem?.fileName ?? '[文件]';
      case MessageType.merger:
        final title = msg.mergeElem?.title;
        if (title != null && title.isNotEmpty) return title;
        return MessageFormatter.bubbleText(msg);
      case MessageType.card:
        final name = msg.cardElem?.nickname;
        if (name != null && name.isNotEmpty) return '[名片] $name';
        return MessageFormatter.bubbleText(msg);
      case MessageType.location:
        final desc = msg.locationElem?.description;
        if (desc != null && desc.isNotEmpty) return '[位置] $desc';
        return MessageFormatter.bubbleText(msg);
      case MessageType.quote:
        final lowerKw = keyword.toLowerCase();
        final reply = msg.quoteElem?.text ?? '';
        if (lowerKw.isNotEmpty &&
            !reply.toLowerCase().contains(lowerKw) &&
            msg.quoteElem?.quoteMessage != null) {
          return MessageFormatter.bubbleText(msg.quoteElem!.quoteMessage!);
        }
        return reply.isNotEmpty ? reply : MessageFormatter.bubbleText(msg);
      default:
        return MessageFormatter.bubbleText(msg);
    }
  }
}

class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.text,
    required this.keyword,
    required this.style,
    required this.highlightColor,
    this.maxLines = 1,
  });

  final String text;
  final String keyword;
  final TextStyle style;
  final Color highlightColor;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    if (keyword.isEmpty) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    final lowerText = text.toLowerCase();
    final lowerKw = keyword.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;

    while (start < text.length) {
      final hit = lowerText.indexOf(lowerKw, start);
      if (hit < 0) {
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }
      if (hit > start) {
        spans.add(TextSpan(text: text.substring(start, hit)));
      }
      final end = hit + keyword.length;
      spans.add(
        TextSpan(
          text: text.substring(hit, end),
          style: style.copyWith(color: highlightColor),
        ),
      );
      start = end;
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
