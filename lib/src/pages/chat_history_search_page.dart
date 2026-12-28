import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/message_formatter.dart';
import '../widgets/wechat_avatar.dart';

/// In-conversation chat history search page visually unified with
/// [GlobalSearchPage]: rounded search bar, green cancel button, horizontal
/// category tabs, card sections, keyword highlighting, and pagination.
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

enum _SearchCategory {
  all,
  media,
  file,
  link,
  voice,
}

class _CategoryMeta {
  const _CategoryMeta({
    required this.category,
    required this.label,
    required this.types,
  });

  final _SearchCategory category;
  final String label;
  final List<int> types;
}

class _ChatHistorySearchPageState extends State<ChatHistorySearchPage> {
  static const int _pageSize = 30;
  static const Duration _debounceDuration = Duration(milliseconds: 250);

  static const List<_CategoryMeta> _tabs = [
    _CategoryMeta(
      category: _SearchCategory.all,
      label: '全部',
      types: <int>[],
    ),
    _CategoryMeta(
      category: _SearchCategory.media,
      label: '图片与视频',
      types: [MessageType.picture, MessageType.video],
    ),
    _CategoryMeta(
      category: _SearchCategory.file,
      label: '文件',
      types: [MessageType.file],
    ),
    _CategoryMeta(
      category: _SearchCategory.link,
      label: '链接',
      types: [MessageType.text, MessageType.atText, MessageType.quote],
    ),
    _CategoryMeta(
      category: _SearchCategory.voice,
      label: '语音',
      types: [MessageType.voice],
    ),
  ];

  static final RegExp _urlPattern =
      RegExp(r'https?://[^\s<>"\u4e00-\u9fa5]+', caseSensitive: false);

  final TextEditingController _ctrl = TextEditingController();
  final List<Message> _results = [];

  Timer? _debounce;
  int _tabIndex = 0;
  bool _searching = false;
  bool _loadingMore = false;
  bool _searched = false;
  bool _hasMore = false;
  int _pageIndex = 1;
  int _requestToken = 0;
  String _lastKeyword = '';
  String? _errorMessage;

  _CategoryMeta get _activeTab => _tabs[_tabIndex];

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String _) {
    setState(() {}); // refresh clear button
    _debounce?.cancel();
    _debounce = Timer(_debounceDuration, () {
      if (!mounted) return;
      _runSearch(reset: true);
    });
  }

  void _selectTab(int index) {
    if (_tabIndex == index) return;
    setState(() {
      _tabIndex = index;
      _errorMessage = null;
    });
    _debounce?.cancel();
    _runSearch(reset: true);
  }

  void _clearResults() {
    _requestToken++;
    setState(() {
      _results.clear();
      _lastKeyword = '';
      _searched = false;
      _searching = false;
      _loadingMore = false;
      _hasMore = false;
      _pageIndex = 1;
      _errorMessage = null;
    });
  }

  Future<void> _runSearch({required bool reset}) async {
    final keyword = _ctrl.text.trim();
    final tab = _activeTab;
    final isAll = tab.category == _SearchCategory.all;
    final isLinkMode = tab.category == _SearchCategory.link;
    final isMediaOrVoice = tab.category == _SearchCategory.media ||
        tab.category == _SearchCategory.voice;

    if (keyword.isEmpty && isAll) {
      _clearResults();
      return;
    }

    // Align with OpenIM filterMsg: picture/video/voice do not support keyword
    // matching (avoid false hits against JSON URLs or fields).
    if (isMediaOrVoice && keyword.isNotEmpty) {
      _requestToken++;
      setState(() {
        _results.clear();
        _lastKeyword = keyword;
        _searched = true;
        _searching = false;
        _loadingMore = false;
        _hasMore = false;
        _pageIndex = 1;
        _errorMessage = null;
      });
      return;
    }

    if (!reset && (_loadingMore || _searching || !_hasMore)) return;

    final token = ++_requestToken;
    var targetPage = reset ? 1 : _pageIndex + 1;

    setState(() {
      if (reset) {
        _searching = true;
        _searched = true;
        _errorMessage = null;
      } else {
        _loadingMore = true;
      }
    });

    try {
      final keywordList = keyword.isNotEmpty
          ? [keyword]
          : (isLinkMode ? const ['http'] : const <String>[]);
      final lowerKw = keyword.toLowerCase();
      final collected = <Message>[];
      var hasMore = false;
      var autoAdvance = 0;

      while (true) {
        final res = await OpenIM.iMManager.messageManager.searchLocalMessages(
          conversationID: widget.conversationID,
          keywordList: keywordList,
          messageTypeList: tab.types,
          pageIndex: targetPage,
          count: _pageSize,
        );
        if (!mounted || token != _requestToken) return;

        final raw = <Message>[];
        for (final item
            in res.searchResultItems ?? const <SearchResultItems>[]) {
          raw.addAll(item.messageList ?? const <Message>[]);
        }

        final filtered = raw.where((msg) {
          final ct = msg.contentType ?? 0;
          if (ct == MessageType.revokeMessageNotification || ct >= 1000) {
            return false;
          }
          if (isLinkMode) {
            final text = _searchableTextForLinks(msg);
            if (!_urlPattern.hasMatch(text)) return false;
            if (lowerKw.isNotEmpty && !text.toLowerCase().contains(lowerKw)) {
              return false;
            }
            return true;
          }
          if (lowerKw.isNotEmpty) {
            return _matchesKeywordByType(msg, lowerKw);
          }
          return true;
        }).toList();

        collected.addAll(filtered);
        hasMore = raw.length >= _pageSize;

        if (reset && collected.isEmpty && hasMore && autoAdvance < 3) {
          autoAdvance++;
          targetPage++;
          continue;
        }
        break;
      }

      setState(() {
        if (reset) {
          _results
            ..clear()
            ..addAll(collected);
        } else {
          final seen = _results
              .map((m) => m.clientMsgID ?? '')
              .where((id) => id.isNotEmpty)
              .toSet();
          for (final m in collected) {
            final id = m.clientMsgID ?? '';
            if (id.isEmpty || seen.add(id)) {
              _results.add(m);
            }
          }
        }
        _lastKeyword = keyword;
        _pageIndex = targetPage;
        _hasMore = hasMore;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted || token != _requestToken) return;
      debugPrint('ChatHistorySearchPage._runSearch failed: $e');
      setState(() {
        _errorMessage = '搜索失败，请重试';
      });
    } finally {
      if (mounted && token == _requestToken) {
        setState(() {
          _searching = false;
          _loadingMore = false;
        });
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
    final tab = _activeTab;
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
                        _runSearch(reset: true);
                      },
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 15,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: tab.category == _SearchCategory.all
                            ? widget.title
                            : '在${tab.label}中搜索',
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
                        _runSearch(reset: true);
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
            onTap: () => _selectTab(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _tabs[i].label,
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
              onPressed: () => _runSearch(reset: true),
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
          '输入关键词搜索聊天记录，或切换上方分类浏览',
          style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
        ),
      );
    }

    if (_searching && _results.isEmpty) {
      return const Center(child: CupertinoActivityIndicator());
    }

    if (_results.isEmpty) {
      return Center(
        child: Text(
          '未找到相关结果',
          style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.pixels >=
            notification.metrics.maxScrollExtent - 160) {
          _runSearch(reset: false);
        }
        return false;
      },
      child: _activeTab.category == _SearchCategory.media
          ? _buildMediaGrid(theme)
          : _buildMessageList(theme),
    );
  }

  Widget _buildMediaGrid(ChatThemeData theme) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      color: theme.surfaceColor,
      child: GridView.builder(
        padding: const EdgeInsets.all(2),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
        ),
        itemCount: _results.length + (_loadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _results.length) {
            return const Center(child: CupertinoActivityIndicator(radius: 8));
          }
          final msg = _results[index];
          final isVideo = msg.contentType == MessageType.video;
          final thumbUrl = isVideo
              ? msg.videoElem?.snapshotUrl
              : (msg.pictureElem?.snapshotPicture?.url ??
                  msg.pictureElem?.sourcePicture?.url);
          return GestureDetector(
            onTap: widget.onTapMessage != null
                ? () => widget.onTapMessage!(msg)
                : null,
            child: ColoredBox(
              color: theme.pageBackground,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumbUrl != null && thumbUrl.isNotEmpty)
                    Image.network(
                      thumbUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(
                        isVideo
                            ? Icons.videocam_outlined
                            : Icons.broken_image_outlined,
                        color: theme.hintTextColor,
                      ),
                    )
                  else
                    Icon(
                      isVideo ? Icons.videocam_outlined : Icons.image_outlined,
                      color: theme.hintTextColor,
                    ),
                  if (isVideo)
                    const Align(
                      alignment: Alignment.bottomLeft,
                      child: Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMessageList(ChatThemeData theme) {
    final sectionTitle = _activeTab.category == _SearchCategory.all
        ? '聊天记录'
        : _activeTab.label;
    return ListView(
      padding: const EdgeInsets.only(top: 10, bottom: 24),
      children: [
        Container(
          color: theme.surfaceColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text(
                  sectionTitle,
                  style: TextStyle(
                    color: theme.secondaryTextColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
              for (var i = 0; i < _results.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 0.5,
                    thickness: 0.5,
                    indent: 68,
                    color: theme.dividerColor,
                  ),
                _buildMessageItem(theme, _results[i]),
              ],
              if (_loadingMore)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Center(child: CupertinoActivityIndicator(radius: 8)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMessageItem(ChatThemeData theme, Message msg) {
    final sender = msg.senderNickname?.trim().isNotEmpty == true
        ? msg.senderNickname!
        : (msg.sendID ?? '');
    final isFile = msg.contentType == MessageType.file;
    final snippet = _displaySnippet(msg, _lastKeyword);

    return InkWell(
      onTap:
          widget.onTapMessage != null ? () => widget.onTapMessage!(msg) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment:
              isFile ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            if (isFile)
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
              )
            else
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
                  if (isFile) ...[
                    _HighlightedText(
                      text: snippet,
                      keyword: _lastKeyword,
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 15,
                      ),
                      highlightColor: theme.primaryColor,
                      maxLines: 1,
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
                  ] else ...[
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
                      text: snippet,
                      keyword: _lastKeyword,
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 15,
                      ),
                      highlightColor: theme.primaryColor,
                      maxLines: 2,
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

  static String _searchableTextForLinks(Message msg) {
    switch (msg.contentType) {
      case MessageType.text:
        return msg.textElem?.content ?? '';
      case MessageType.atText:
        return msg.atTextElem?.text ?? '';
      case MessageType.quote:
        return msg.quoteElem?.text ?? '';
      default:
        return MessageFormatter.bubbleText(msg);
    }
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
        return hit(msg.cardElem?.nickname);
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
    this.maxLines = 2,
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
