import 'dart:io';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/image_path_resolver.dart';
import '../utils/message_formatter.dart';
import '../widgets/wechat_avatar.dart';
import 'image_viewer_page.dart';

/// Read-only WeChat-style detail page for merged forward (`merger`) messages.
class MergedMessagesPage extends StatefulWidget {
  const MergedMessagesPage({
    super.key,
    required this.mergeElem,
    this.onSaveImage,
    this.onTapVideo,
    this.onTapCard,
    this.onTapVoice,
    this.playingVoiceMessageId,
  });

  final MergeElem mergeElem;
  final ValueChanged<ImageViewerItem>? onSaveImage;
  final ValueChanged<Message>? onTapVideo;
  final ValueChanged<CardElem>? onTapCard;
  final ValueChanged<Message>? onTapVoice;
  final ValueListenable<String?>? playingVoiceMessageId;

  @override
  State<MergedMessagesPage> createState() => _MergedMessagesPageState();
}

class _MergedMessagesPageState extends State<MergedMessagesPage> {
  late List<Message> _messages;
  late List<ImageViewerItem> _galleryItems;
  late Map<int, int> _indexToGalleryPos;
  late Map<int, String?> _videoLocalPaths;

  @override
  void initState() {
    super.initState();
    _prepareMediaCache();
  }

  @override
  void didUpdateWidget(covariant MergedMessagesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mergeElem != widget.mergeElem) {
      _prepareMediaCache();
    }
  }

  void _prepareMediaCache() {
    _messages = widget.mergeElem.multiMessage ?? const <Message>[];
    _galleryItems = <ImageViewerItem>[];
    _indexToGalleryPos = <int, int>{};
    _videoLocalPaths = <int, String?>{};

    for (var i = 0; i < _messages.length; i++) {
      final m = _messages[i];
      if (m.contentType == MessageType.picture) {
        final url = _firstNonEmpty(
          m.pictureElem?.sourcePicture?.url,
          m.pictureElem?.snapshotPicture?.url,
        );
        final thumbUrl = _firstNonEmpty(
          m.pictureElem?.snapshotPicture?.url,
          m.pictureElem?.sourcePicture?.url,
        );
        final localPath =
            ImagePathResolver.resolveExisting(m.pictureElem?.sourcePath);
        if (url.isEmpty && localPath == null) continue;
        _indexToGalleryPos[i] = _galleryItems.length;
        _galleryItems.add(
          ImageViewerItem(
            url: url,
            thumbnailUrl: thumbUrl.isNotEmpty ? thumbUrl : null,
            localPath: localPath,
            heroTag: 'merged_${m.clientMsgID ?? i}_$i',
          ),
        );
      } else if (m.contentType == MessageType.video) {
        _videoLocalPaths[i] =
            ImagePathResolver.resolveExisting(m.videoElem?.snapshotPath);
      }
    }
  }

  static String _firstNonEmpty(String? first, String? second) {
    final a = first?.trim() ?? '';
    if (a.isNotEmpty) return a;
    return second?.trim() ?? '';
  }

  String _formatDateRangeLabel() {
    final times = _messages
        .map((m) => m.sendTime ?? 0)
        .where((t) => t > 0)
        .toList()
      ..sort();
    if (times.isEmpty) return '';
    String fmt(int ms) {
      final dt = DateTime.fromMillisecondsSinceEpoch(ms);
      return '${dt.year}年${dt.month}月${dt.day}日';
    }

    final first = fmt(times.first);
    final last = fmt(times.last);
    return first == last ? first : '$first - $last';
  }

  Widget _buildDateRangeHeader(ChatThemeData theme, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 6),
      child: Row(
        children: [
          Expanded(
            child: Divider(
              height: 0.5,
              thickness: 0.5,
              color: theme.dividerColor,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              label,
              style: TextStyle(
                color: theme.secondaryTextColor,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: Divider(
              height: 0.5,
              thickness: 0.5,
              color: theme.dividerColor,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final title = widget.mergeElem.title?.trim().isNotEmpty == true
        ? widget.mergeElem.title!
        : '聊天记录';
    final dateRange = _formatDateRangeLabel();
    final hasHeader = dateRange.isNotEmpty;

    return Scaffold(
      backgroundColor: theme.surfaceColor,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          title,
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
      body: _messages.isEmpty
          ? Center(
              child: Text(
                '暂无消息内容',
                style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: _messages.length + (hasHeader ? 1 : 0),
              separatorBuilder: (_, idx) => hasHeader && idx == 0
                  ? const SizedBox.shrink()
                  : Divider(
                      height: 0.5,
                      thickness: 0.5,
                      indent: 64,
                      color: theme.dividerColor,
                    ),
              itemBuilder: (context, rawIndex) {
                if (hasHeader && rawIndex == 0) {
                  return _buildDateRangeHeader(theme, dateRange);
                }
                final index = hasHeader ? rawIndex - 1 : rawIndex;
                final msg = _messages[index];
                final sender = msg.senderNickname?.trim().isNotEmpty == true
                    ? msg.senderNickname!
                    : (msg.sendID ?? '');

                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WeChatAvatar(
                        url: msg.senderFaceUrl,
                        name: sender,
                        size: 38,
                        radius: 5,
                      ),
                      const SizedBox(width: 10),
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
                            const SizedBox(height: 5),
                            Builder(
                              builder: (_) {
                                final ff =
                                    MessageFormatter.parseForwardSource(msg);
                                if (ff == null) return const SizedBox.shrink();
                                final label = ff.nickname.isNotEmpty
                                    ? '已转发自 ${ff.nickname}'
                                    : '已转发';
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.shortcut_rounded,
                                        size: 12,
                                        color: theme.primaryColor,
                                      ),
                                      const SizedBox(width: 3),
                                      Flexible(
                                        child: Text(
                                          label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: theme.primaryColor,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            _buildContent(context, theme, msg, index),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    ChatThemeData theme,
    Message msg,
    int index,
  ) {
    final galleryPos = _indexToGalleryPos[index];
    if (msg.contentType == MessageType.picture && galleryPos != null) {
      final picUrl = _firstNonEmpty(
        msg.pictureElem?.snapshotPicture?.url,
        msg.pictureElem?.sourcePicture?.url,
      );
      final localPath = _galleryItems[galleryPos].localPath;
      return GestureDetector(
        onTap: () => ImageViewerPage.openGallery(
          context,
          items: _galleryItems,
          initialIndex: galleryPos,
          onSaveImage: widget.onSaveImage,
        ),
        child: Hero(
          tag: _galleryItems[galleryPos].heroTag!,
          child: _buildThumbnail(
            theme: theme,
            url: picUrl,
            localPath: localPath,
          ),
        ),
      );
    }

    if (msg.contentType == MessageType.video) {
      return _buildVideoThumbnail(theme, msg, _videoLocalPaths[index]);
    }

    if (msg.contentType == MessageType.card && msg.cardElem != null) {
      return _buildContactCard(theme, msg.cardElem!);
    }

    if (msg.contentType == MessageType.voice) {
      return _buildVoiceBubble(theme, msg);
    }

    if (msg.contentType == MessageType.merger && msg.mergeElem != null) {
      return _buildNestedMergerCard(context, theme, msg.mergeElem!);
    }

    return Text(
      MessageFormatter.bubbleText(msg),
      style: TextStyle(
        color: theme.primaryTextColor,
        fontSize: 15,
        height: 1.35,
      ),
    );
  }

  Widget _buildVideoThumbnail(
    ChatThemeData theme,
    Message msg,
    String? localSnapPath,
  ) {
    final elem = msg.videoElem;
    final snapUrl = elem?.snapshotUrl?.trim() ?? '';
    final duration = MessageFormatter.formatDuration(elem?.duration);
    final hasSnap = localSnapPath != null || snapUrl.isNotEmpty;

    return GestureDetector(
      onTap: widget.onTapVideo != null ? () => widget.onTapVideo!(msg) : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: SizedBox(
          width: 160,
          height: 100,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasSnap)
                _buildThumbnailImage(
                  theme: theme,
                  url: snapUrl,
                  localPath: localSnapPath,
                  darkPlaceholder: true,
                )
              else
                const ColoredBox(color: Color(0xFF1F1F1F)),
              const ColoredBox(color: Color(0x26000000)),
              Center(
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: const Color(0x66000000),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xCCFFFFFF),
                      width: 1.5,
                    ),
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
              if (duration.isNotEmpty)
                Positioned(
                  right: 6,
                  bottom: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x88000000),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      duration,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        height: 1.15,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVoiceBubble(ChatThemeData theme, Message msg) {
    final secs = msg.soundElem?.duration ?? 0;
    final label = secs > 0 ? '$secs"' : '语音';
    final width = 76.0 + (secs.clamp(0, 60) * 1.4);
    final msgId = msg.clientMsgID;

    Widget buildBar(bool isPlaying) {
      final accent = isPlaying ? theme.primaryColor : theme.primaryTextColor;
      return InkWell(
        onTap: widget.onTapVoice != null ? () => widget.onTapVoice!(msg) : null,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: width,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: theme.pageBackground,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isPlaying ? theme.primaryColor : theme.dividerColor,
              width: 0.6,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isPlaying ? Icons.volume_up_rounded : Icons.graphic_eq_rounded,
                color: accent,
                size: 18,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: accent,
                  fontSize: 13.5,
                  fontWeight: isPlaying ? FontWeight.w500 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (widget.playingVoiceMessageId == null || msgId == null || msgId.isEmpty) {
      return buildBar(false);
    }
    return ValueListenableBuilder<String?>(
      valueListenable: widget.playingVoiceMessageId!,
      builder: (_, playingId, __) => buildBar(playingId == msgId),
    );
  }

  Widget _buildContactCard(ChatThemeData theme, CardElem elem) {
    final nick = elem.nickname?.trim() ?? '';
    final uid = elem.userID?.trim() ?? '';
    final name = nick.isNotEmpty ? nick : (uid.isNotEmpty ? uid : '未知用户');

    return InkWell(
      onTap: widget.onTapCard != null ? () => widget.onTapCard!(elem) : null,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 210,
        decoration: BoxDecoration(
          color: theme.pageBackground,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: theme.dividerColor, width: 0.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
              child: Row(
                children: [
                  WeChatAvatar(
                    url: elem.faceURL,
                    name: name,
                    size: 36,
                    radius: 5,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                '个人名片',
                style: TextStyle(
                  color: theme.secondaryTextColor,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNestedMergerCard(
    BuildContext context,
    ChatThemeData theme,
    MergeElem nested,
  ) {
    final nestedTitle =
        nested.title?.trim().isNotEmpty == true ? nested.title! : '聊天记录';
    final abstracts =
        (nested.abstractList ?? const <String>[]).take(3).toList();

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MergedMessagesPage(
            mergeElem: nested,
            onSaveImage: widget.onSaveImage,
            onTapVideo: widget.onTapVideo,
            onTapCard: widget.onTapCard,
            onTapVoice: widget.onTapVoice,
            playingVoiceMessageId: widget.playingVoiceMessageId,
          ),
        ),
      ),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 220,
        decoration: BoxDecoration(
          color: theme.pageBackground,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: theme.dividerColor, width: 0.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nestedTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (abstracts.isNotEmpty) const SizedBox(height: 3),
                  for (final line in abstracts)
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.secondaryTextColor,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                ],
              ),
            ),
            Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                '聊天记录',
                style: TextStyle(
                  color: theme.secondaryTextColor,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThumbnail({
    required ChatThemeData theme,
    required String url,
    required String? localPath,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: 80,
          minHeight: 80,
          maxWidth: 160,
          maxHeight: 200,
        ),
        child: _buildThumbnailImage(
          theme: theme,
          url: url,
          localPath: localPath,
        ),
      ),
    );
  }

  Widget _buildThumbnailImage({
    required ChatThemeData theme,
    required String url,
    required String? localPath,
    bool darkPlaceholder = false,
  }) {
    Widget placeholder({required bool failed}) {
      if (darkPlaceholder) {
        return const ColoredBox(color: Color(0xFF1F1F1F));
      }
      return Material(
        type: MaterialType.transparency,
        child: Container(
          width: 140,
          height: 100,
          color: theme.pageBackground,
          alignment: Alignment.center,
          child: failed
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.broken_image_outlined,
                      size: 28,
                      color: theme.hintTextColor,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '图片加载失败',
                      style: TextStyle(
                        color: theme.hintTextColor,
                        fontSize: 11,
                      ),
                    ),
                  ],
                )
              : SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.hintTextColor,
                  ),
                ),
        ),
      );
    }

    Widget buildNetworkImage() {
      return ExtendedImage.network(
        url,
        fit: BoxFit.cover,
        cache: true,
        retries: 1,
        timeRetry: const Duration(milliseconds: 500),
        timeLimit: const Duration(seconds: 6),
        loadStateChanged: (state) {
          switch (state.extendedImageLoadState) {
            case LoadState.loading:
              return placeholder(failed: false);
            case LoadState.failed:
              return placeholder(failed: true);
            case LoadState.completed:
              return null;
          }
        },
      );
    }

    if (localPath != null) {
      return ExtendedImage.file(
        File(localPath),
        fit: BoxFit.cover,
        loadStateChanged: (state) {
          if (state.extendedImageLoadState == LoadState.failed) {
            return url.isNotEmpty
                ? buildNetworkImage()
                : placeholder(failed: true);
          }
          return null;
        },
      );
    }
    return buildNetworkImage();
  }
}
