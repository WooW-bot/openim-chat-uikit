import 'dart:async';
import 'dart:io';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/image_path_resolver.dart';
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

  static String _firstNonEmpty(String? first, String? second) {
    final a = first?.trim() ?? '';
    if (a.isNotEmpty) return a;
    return second?.trim() ?? '';
  }

  String _monthLabel(int? sendTimeMs) {
    if (sendTimeMs == null || sendTimeMs <= 0) return '更早';
    final dt = DateTime.fromMillisecondsSinceEpoch(sendTimeMs);
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month) return '本月';
    return '${dt.year}年${dt.month}月';
  }

  Widget _buildMediaTile(ChatThemeData theme, Message msg) {
    final isVideo = msg.contentType == MessageType.video;
    final rawLocal =
        isVideo ? msg.videoElem?.snapshotPath : msg.pictureElem?.sourcePath;
    final localPath = ImagePathResolver.resolveExisting(rawLocal);
    final thumbUrl = isVideo
        ? (msg.videoElem?.snapshotUrl?.trim() ?? '')
        : _firstNonEmpty(
            msg.pictureElem?.snapshotPicture?.url,
            msg.pictureElem?.sourcePicture?.url,
          );
    final duration =
        isVideo ? MessageFormatter.formatDuration(msg.videoElem?.duration) : '';

    Widget fallbackIcon({required bool failed}) => Center(
          child: Icon(
            isVideo
                ? Icons.videocam_outlined
                : (failed
                    ? Icons.broken_image_outlined
                    : Icons.image_outlined),
            color: isVideo ? Colors.white54 : theme.hintTextColor,
            size: 22,
          ),
        );

    Widget buildNet() => ExtendedImage.network(
          thumbUrl,
          fit: BoxFit.cover,
          cache: true,
          retries: 1,
          timeRetry: const Duration(milliseconds: 500),
          timeLimit: const Duration(seconds: 6),
          loadStateChanged: (state) {
            switch (state.extendedImageLoadState) {
              case LoadState.loading:
                return ColoredBox(
                  color:
                      isVideo ? const Color(0xFF1F1F1F) : theme.pageBackground,
                );
              case LoadState.failed:
                return fallbackIcon(failed: true);
              case LoadState.completed:
                return null;
            }
          },
        );

    Widget media;
    if (localPath != null) {
      media = ExtendedImage.file(
        File(localPath),
        fit: BoxFit.cover,
        loadStateChanged: (state) {
          if (state.extendedImageLoadState == LoadState.failed) {
            return thumbUrl.isNotEmpty
                ? buildNet()
                : fallbackIcon(failed: true);
          }
          return null;
        },
      );
    } else if (thumbUrl.isNotEmpty) {
      media = buildNet();
    } else {
      media = fallbackIcon(failed: false);
    }

    return GestureDetector(
      onTap:
          widget.onTapMessage != null ? () => widget.onTapMessage!(msg) : null,
      child: ColoredBox(
        color: isVideo ? const Color(0xFF1F1F1F) : theme.pageBackground,
        child: Stack(
          fit: StackFit.expand,
          children: [
            media,
            if (isVideo)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(5, 14, 5, 4),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00000000),
                        Color(0x99000000),
                      ],
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.videocam,
                        color: Colors.white,
                        size: 14,
                      ),
                      const Spacer(),
                      if (duration.isNotEmpty)
                        Text(
                          duration,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            height: 1.1,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaGrid(ChatThemeData theme) {
    // Group results by month while preserving original order.
    final groups = <({String label, List<Message> items})>[];
    final labelToIdx = <String, int>{};
    for (final msg in _results) {
      final label = _monthLabel(msg.sendTime);
      final idx = labelToIdx[label];
      if (idx == null) {
        labelToIdx[label] = groups.length;
        groups.add((label: label, items: <Message>[msg]));
      } else {
        groups[idx].items.add(msg);
      }
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      color: theme.surfaceColor,
      child: CustomScrollView(
        slivers: [
          for (final group in groups) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: Text(
                  group.label,
                  style: TextStyle(
                    color: theme.secondaryTextColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 2,
                  crossAxisSpacing: 2,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) =>
                      _buildMediaTile(theme, group.items[index]),
                  childCount: group.items.length,
                ),
              ),
            ),
          ],
          if (_loadingMore)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CupertinoActivityIndicator(radius: 9)),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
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
    final lowerKw = keyword.toLowerCase();
    switch (msg.contentType) {
      case MessageType.file:
        return msg.fileElem?.fileName ?? '[文件]';
      case MessageType.merger:
        final title = msg.mergeElem?.title?.trim() ?? '';
        if (lowerKw.isNotEmpty && !title.toLowerCase().contains(lowerKw)) {
          final multi = msg.mergeElem?.multiMessage;
          if (multi != null) {
            for (final sub in multi) {
              if (_matchesKeywordByType(sub, lowerKw)) {
                final subSnippet = _displaySnippet(sub, keyword);
                if (subSnippet.isNotEmpty) {
                  return title.isNotEmpty
                      ? '$title：$subSnippet'
                      : subSnippet;
                }
              }
            }
          }
        }
        if (title.isNotEmpty) return title;
        return MessageFormatter.bubbleText(msg);
      case MessageType.card:
        final name = msg.cardElem?.nickname?.trim() ?? '';
        final uid = msg.cardElem?.userID?.trim() ?? '';
        final label = name.isNotEmpty ? name : uid;
        if (label.isNotEmpty) return '[名片] $label';
        return MessageFormatter.bubbleText(msg);
      case MessageType.voice:
        final secs = msg.soundElem?.duration ?? 0;
        return secs > 0 ? '[语音] $secs"' : '[语音]';
      case MessageType.location:
        final desc = msg.locationElem?.description;
        if (desc != null && desc.isNotEmpty) return '[位置] $desc';
        return MessageFormatter.bubbleText(msg);
      case MessageType.quote:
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
