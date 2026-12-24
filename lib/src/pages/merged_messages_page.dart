import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/message_formatter.dart';
import '../widgets/wechat_avatar.dart';
import 'image_viewer_page.dart';

/// Read-only WeChat-style detail page for merged forward (`merger`) messages.
class MergedMessagesPage extends StatelessWidget {
  const MergedMessagesPage({
    super.key,
    required this.mergeElem,
  });

  final MergeElem mergeElem;

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final title = mergeElem.title?.trim().isNotEmpty == true
        ? mergeElem.title!
        : '聊天记录';
    final messages = mergeElem.multiMessage ?? const <Message>[];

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
                final picUrl = msg.pictureElem?.snapshotPicture?.url ??
                    msg.pictureElem?.sourcePicture?.url;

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
                                  _formatTime(msg.sendTime),
                                  style: TextStyle(
                                    color: theme.hintTextColor,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            if (msg.contentType == MessageType.picture &&
                                picUrl != null &&
                                picUrl.isNotEmpty)
                              GestureDetector(
                                onTap: () => ImageViewerPage.open(
                                  context,
                                  msg.pictureElem?.sourcePicture?.url ?? picUrl,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(5),
                                  child: Image.network(
                                    picUrl,
                                    width: 140,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Text(
                                      '[图片]',
                                      style: TextStyle(
                                        color: theme.primaryTextColor,
                                        fontSize: 15,
                                      ),
                                    ),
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

  static String _formatTime(int? millis) {
    if (millis == null || millis <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$mm/$dd $hh:$min';
  }
}
