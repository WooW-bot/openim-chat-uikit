import 'dart:io';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/image_path_resolver.dart';
import '../widgets/wechat_avatar.dart';

/// Full-screen WeChat-style "选择一个聊天" picker for single and merged forward.
///
/// Includes:
/// - theme-aware top bar (`取消` + centered `选择一个聊天`)
/// - search bar with capped auto-pagination + manual load-more fallback
/// - `最近聊天` section header
/// - WeChat-style `发送给：` confirmation dialog before returning the target
class ForwardTargetPage extends StatefulWidget {
  const ForwardTargetPage({
    super.key,
    required this.previewSummary,
    this.previewImageUrl,
    this.previewLocalPath,
  });

  /// Short preview line shown inside the confirmation dialog
  /// (e.g. `[图片]`, `[聊天记录] A和B的聊天记录`).
  final String previewSummary;

  /// Optional remote thumbnail URL shown when forwarding a single image.
  final String? previewImageUrl;

  /// Optional local file path shown (with URL fallback) when forwarding a
  /// single image.
  final String? previewLocalPath;

  static Future<ConversationInfo?> pick(
    BuildContext context, {
    required String previewSummary,
    String? previewImageUrl,
    String? previewLocalPath,
  }) {
    return Navigator.of(context).push<ConversationInfo>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ForwardTargetPage(
          previewSummary: previewSummary,
          previewImageUrl: previewImageUrl,
          previewLocalPath: previewLocalPath,
        ),
      ),
    );
  }

  @override
  State<ForwardTargetPage> createState() => _ForwardTargetPageState();
}

class _ForwardTargetPageState extends State<ForwardTargetPage> {
  static const int _pageSize = 50;
  static const int _maxAutoSearchPages = 3;

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<ConversationInfo> _conversations = <ConversationInfo>[];

  bool _loading = false;
  bool _hasMore = true;
  int _rawOffset = 0;
  int _autoSearchPagesUsed = 0;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadMore();
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 120) {
      _loadMore();
    }
  }

  Future<void> _loadMore({bool fromSearchAuto = false}) async {
    if (_loading || !_hasMore) return;
    if (fromSearchAuto && _autoSearchPagesUsed >= _maxAutoSearchPages) return;
    if (fromSearchAuto) {
      _autoSearchPagesUsed++;
    }
    setState(() => _loading = true);
    try {
      final page = await OpenIM.iMManager.conversationManager
          .getConversationListSplit(
        offset: _rawOffset,
        count: _pageSize,
      );
      if (!mounted) return;
      _rawOffset += page.length;
      setState(() {
        final seen = _conversations.map((c) => c.conversationID).toSet();
        for (final c in page) {
          if (seen.add(c.conversationID)) {
            _conversations.add(c);
          }
        }
        _hasMore = page.length >= _pageSize;
        _loading = false;
      });
      if (_query.trim().isNotEmpty &&
          _filtered.isEmpty &&
          _hasMore &&
          _autoSearchPagesUsed < _maxAutoSearchPages) {
        await _loadMore(fromSearchAuto: true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  List<ConversationInfo> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _conversations;
    return _conversations.where((c) {
      final name = (c.showName ?? '').toLowerCase();
      final id = c.conversationID.toLowerCase();
      return name.contains(q) || id.contains(q);
    }).toList();
  }

  String _displayName(ConversationInfo c) {
    final name = c.showName?.trim() ?? '';
    return name.isNotEmpty ? name : c.conversationID;
  }

  bool _isGroup(ConversationInfo c) {
    return c.groupID?.isNotEmpty == true;
  }

  Widget _buildDialogPreview(ChatThemeData theme) {
    final localPath = ImagePathResolver.resolveExisting(widget.previewLocalPath);
    final url = widget.previewImageUrl?.trim() ?? '';
    final fallbackText = Text(
      widget.previewSummary,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: theme.secondaryTextColor,
        fontSize: 13.5,
        height: 1.35,
      ),
    );

    if (localPath == null && url.isEmpty) {
      return fallbackText;
    }

    Widget buildNet() => ExtendedImage.network(
          url,
          fit: BoxFit.contain,
          cache: true,
          retries: 1,
          timeRetry: const Duration(milliseconds: 500),
          timeLimit: const Duration(seconds: 6),
          loadStateChanged: (state) {
            if (state.extendedImageLoadState == LoadState.failed) {
              return Center(child: fallbackText);
            }
            if (state.extendedImageLoadState == LoadState.loading) {
              return Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.hintTextColor,
                  ),
                ),
              );
            }
            return null;
          },
        );

    final image = localPath != null
        ? ExtendedImage.file(
            File(localPath),
            fit: BoxFit.contain,
            loadStateChanged: (state) {
              if (state.extendedImageLoadState == LoadState.failed) {
                return url.isNotEmpty ? buildNet() : Center(child: fallbackText);
              }
              return null;
            },
          )
        : buildNet();

    return Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 140),
          child: image,
        ),
      ),
    );
  }

  Future<void> _confirmAndReturn(ConversationInfo target) async {
    final theme = ChatThemeData.of(context);
    final name = _displayName(target);
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black45,
      builder: (dlgCtx) => Dialog(
        backgroundColor: theme.surfaceColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 40),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '发送给：',
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        WeChatAvatar(
                          url: target.faceURL,
                          name: name,
                          size: 40,
                          radius: 5,
                          isGroup: _isGroup(target),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.primaryTextColor,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (_isGroup(target)) ...[
                                const SizedBox(height: 2),
                                Text(
                                  '群聊',
                                  style: TextStyle(
                                    color: theme.secondaryTextColor,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (widget.previewSummary.trim().isNotEmpty ||
                        (widget.previewImageUrl?.trim().isNotEmpty ?? false) ||
                        (widget.previewLocalPath?.trim().isNotEmpty ??
                            false)) ...[
                      const SizedBox(height: 14),
                      Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: theme.dividerColor,
                      ),
                      const SizedBox(height: 12),
                      _buildDialogPreview(theme),
                    ],
                  ],
                ),
              ),
              Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
              SizedBox(
                height: 50,
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => Navigator.pop(dlgCtx, false),
                        child: Center(
                          child: Text(
                            '取消',
                            style: TextStyle(
                              color: theme.primaryTextColor,
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                    VerticalDivider(
                      width: 0.5,
                      thickness: 0.5,
                      color: theme.dividerColor,
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () => Navigator.pop(dlgCtx, true),
                        child: Center(
                          child: Text(
                            '发送',
                            style: TextStyle(
                              color: theme.primaryColor,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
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
    if (confirmed == true && mounted) {
      Navigator.of(context).pop(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final items = _filtered;
    final hasQuery = _query.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: theme.surfaceColor,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leadingWidth: 68,
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(
              color: theme.primaryTextColor,
              fontSize: 15,
            ),
          ),
        ),
        title: Text(
          '选择一个聊天',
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
      body: Column(
        children: [
          ColoredBox(
            color: theme.pageBackground,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) {
                  setState(() {
                    _query = v;
                    _autoSearchPagesUsed = 0;
                  });
                  if (v.trim().isNotEmpty && _filtered.isEmpty && _hasMore) {
                    _loadMore(fromSearchAuto: true);
                  }
                },
                style: TextStyle(
                  color: theme.primaryTextColor,
                  fontSize: 14.5,
                ),
                decoration: InputDecoration(
                  hintText: '搜索',
                  hintStyle: TextStyle(
                    color: theme.hintTextColor,
                    fontSize: 14.5,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    size: 19,
                    color: theme.hintTextColor,
                  ),
                  suffixIcon: hasQuery
                      ? IconButton(
                          icon: Icon(
                            Icons.cancel,
                            size: 17,
                            color: theme.hintTextColor,
                          ),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {
                              _query = '';
                              _autoSearchPagesUsed = 0;
                            });
                          },
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: theme.surfaceColor,
                  contentPadding: const EdgeInsets.symmetric(vertical: 9),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          if (!hasQuery)
            Container(
              width: double.infinity,
              color: theme.pageBackground,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: Text(
                '最近聊天',
                style: TextStyle(
                  color: theme.secondaryTextColor,
                  fontSize: 12.5,
                ),
              ),
            ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: _loading
                        ? SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.hintTextColor,
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                hasQuery ? '未找到匹配会话' : '暂无会话',
                                style: TextStyle(
                                  color: theme.hintTextColor,
                                  fontSize: 14,
                                ),
                              ),
                              if (hasQuery && _hasMore) ...[
                                const SizedBox(height: 12),
                                TextButton(
                                  onPressed: () => _loadMore(),
                                  child: Text(
                                    '加载更多会话继续搜索',
                                    style: TextStyle(
                                      color: theme.primaryColor,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                  )
                : ListView.separated(
                    controller: _scrollCtrl,
                    itemCount: items.length + (_loading ? 1 : 0),
                    separatorBuilder: (_, __) => Divider(
                      height: 0.5,
                      thickness: 0.5,
                      indent: 68,
                      color: theme.dividerColor,
                    ),
                    itemBuilder: (_, i) {
                      if (i >= items.length) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Center(
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: theme.hintTextColor,
                              ),
                            ),
                          ),
                        );
                      }
                      final c = items[i];
                      final name = _displayName(c);
                      return InkWell(
                        onTap: () => _confirmAndReturn(c),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              WeChatAvatar(
                                url: c.faceURL,
                                name: name,
                                size: 40,
                                radius: 5,
                                isGroup: _isGroup(c),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: theme.primaryTextColor,
                                    fontSize: 15.5,
                                  ),
                                ),
                              ),
                              if (_isGroup(c))
                                Text(
                                  '群聊',
                                  style: TextStyle(
                                    color: theme.hintTextColor,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
