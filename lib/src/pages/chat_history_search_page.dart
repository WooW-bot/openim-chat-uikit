import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/message_formatter.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style local chat history search page powered by `searchLocalMessages`.
class ChatHistorySearchPage extends StatefulWidget {
  const ChatHistorySearchPage({
    super.key,
    required this.conversationID,
    this.title = '查找聊天内容',
    this.onTapMessage,
  });

  final String conversationID;
  final String title;
  final ValueChanged<Message>? onTapMessage;

  @override
  State<ChatHistorySearchPage> createState() => _ChatHistorySearchPageState();
}

class _ChatHistorySearchPageState extends State<ChatHistorySearchPage> {
  final TextEditingController _ctrl = TextEditingController();
  final List<Message> _results = [];
  bool _searching = false;
  bool _searched = false;
  int _selectedFilter = 0; // 0: 全部, 1: 图片, 2: 视频, 3: 文件

  static const _filters = [
    (label: '全部', types: <int>[]),
    (label: '图片', types: [MessageType.picture]),
    (label: '视频', types: [MessageType.video]),
    (label: '文件', types: [MessageType.file]),
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final keyword = _ctrl.text.trim();
    final filterTypes = _filters[_selectedFilter].types;
    if (keyword.isEmpty && filterTypes.isEmpty) {
      setState(() {
        _results.clear();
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
      final res = await OpenIM.iMManager.messageManager.searchLocalMessages(
        conversationID: widget.conversationID,
        keywordList: keyword.isEmpty ? const [] : [keyword],
        messageTypeList: filterTypes,
        count: 50,
      );
      if (!mounted) return;
      final collected = <Message>[];
      for (final item in res.searchResultItems ?? const <SearchResultItems>[]) {
        collected.addAll(item.messageList ?? const <Message>[]);
      }
      _results
        ..clear()
        ..addAll(collected);
    } finally {
      if (mounted) setState(() => _searching = false);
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
              hintText: widget.title,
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
      body: Column(
        children: [
          Container(
            color: theme.surfaceColor,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                for (var i = 0; i < _filters.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(_filters[i].label),
                      selected: _selectedFilter == i,
                      onSelected: (_) {
                        if (_selectedFilter == i) return;
                        setState(() => _selectedFilter = i);
                        _search();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
          Expanded(child: _buildBody(theme)),
        ],
      ),
    );
  }

  Widget _buildBody(ChatThemeData theme) {
    if (_searching && _results.isEmpty) {
      return const SizedBox.shrink();
    }
    if (!_searched) {
      return Center(
        child: Text(
          '输入关键词搜索聊天记录',
          style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Text(
          '没有找到相关聊天记录',
          style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
        ),
      );
    }

    return ListView.separated(
      itemCount: _results.length,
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
        final msg = _results[index];
        final sender = msg.senderNickname?.trim().isNotEmpty == true
            ? msg.senderNickname!
            : (msg.sendID ?? '');
        return Material(
          color: theme.surfaceColor,
          child: InkWell(
            onTap: widget.onTapMessage != null
                ? () => widget.onTapMessage!(msg)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                        Text(
                          MessageFormatter.bubbleText(msg),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.primaryTextColor,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
