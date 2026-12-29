import 'dart:io';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/image_path_resolver.dart';
import '../utils/message_formatter.dart';
import '../widgets/wechat_avatar.dart';
import 'image_viewer_page.dart';

/// Read-only WeChat-style detail page for merged forward (`merger`) messages.
class MergedMessagesPage extends StatelessWidget {
  const MergedMessagesPage({
    super.key,
    required this.mergeElem,
    this.onSaveImage,
  });

  final MergeElem mergeElem;
  final ValueChanged<ImageViewerItem>? onSaveImage;

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final title = mergeElem.title?.trim().isNotEmpty == true
        ? mergeElem.title!
        : '聊天记录';
    final messages = mergeElem.multiMessage ?? const <Message>[];

    // Pre-build gallery entries for all picture messages so users can swipe
    // across images inside the merged record and save them.
    final pictureIndices = <int>[];
    final galleryItems = <ImageViewerItem>[];
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      if (m.contentType != MessageType.picture) continue;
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
      pictureIndices.add(i);
      galleryItems.add(
        ImageViewerItem(
          url: url,
          thumbnailUrl: thumbUrl.isNotEmpty ? thumbUrl : null,
          localPath: localPath,
          heroTag: 'merged_${m.clientMsgID ?? i}_$i',
        ),
      );
    }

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
      body: messages.isEmpty
          ? Center(
              child: Text(
                '暂无消息内容',
                style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: messages.length,
              separatorBuilder: (_, __) => Divider(
                height: 0.5,
                thickness: 0.5,
                indent: 64,
                color: theme.dividerColor,
              ),
              itemBuilder: (context, index) {
                final msg = messages[index];
                final sender = msg.senderNickname?.trim().isNotEmpty == true
                    ? msg.senderNickname!
                    : (msg.sendID ?? '');
                final picUrl = _firstNonEmpty(
                  msg.pictureElem?.snapshotPicture?.url,
                  msg.pictureElem?.sourcePicture?.url,
                );
                final galleryPos = pictureIndices.indexOf(index);
                final localPath = galleryPos >= 0
                    ? galleryItems[galleryPos].localPath
                    : null;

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
                            if (msg.contentType == MessageType.picture &&
                                galleryPos >= 0)
                              GestureDetector(
                                onTap: () => ImageViewerPage.openGallery(
                                  context,
                                  items: galleryItems,
                                  initialIndex: galleryPos,
                                  onSaveImage: onSaveImage,
                                ),
                                child: Hero(
                                  tag: galleryItems[galleryPos].heroTag!,
                                  child: _buildThumbnail(
                                    theme: theme,
                                    url: picUrl,
                                    localPath: localPath,
                                  ),
                                ),
                              )
                            else
                              Text(
                                MessageFormatter.bubbleText(msg),
                                style: TextStyle(
                                  color: theme.primaryTextColor,
                                  fontSize: 15,
                                  height: 1.35,
                                ),
                              ),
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

  static String _firstNonEmpty(String? first, String? second) {
    final a = first?.trim() ?? '';
    if (a.isNotEmpty) return a;
    return second?.trim() ?? '';
  }

  Widget _buildThumbnail({
    required ChatThemeData theme,
    required String url,
    required String? localPath,
  }) {
    Widget placeholder({required bool failed}) {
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

    Widget image;
    if (localPath != null) {
      image = ExtendedImage.file(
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
    } else {
      image = buildNetworkImage();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: 80,
          minHeight: 80,
          maxWidth: 160,
          maxHeight: 200,
        ),
        child: image,
      ),
    );
  }
}
