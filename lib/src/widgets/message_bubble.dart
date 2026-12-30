import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:extended_image/extended_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../utils/image_path_resolver.dart';
import '../utils/message_formatter.dart';
import 'wechat_avatar.dart';

/// WeChat-style chat bubble supporting text, media cards, system tips,
/// optional group sender nickname, and send-status indicators.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.isSelf,
    this.isHighlighted = false,
    this.isPlayingVoice = false,
    this.uploadProgress,
    this.showSenderName = false,
    this.showReadStatus = false,
    this.showMessageTime = false,
    this.onTap,
    this.onLongPress,
    this.onLongPressWithRect,
    this.onRetry,
    this.onReEdit,
    this.onTapAvatar,
    this.onTapLink,
    this.onTapQuote,
    this.quoteRevoked = false,
    this.customMessageBuilder,
  });

  final Message message;
  final bool isSelf;
  final bool isHighlighted;
  final bool isPlayingVoice;
  final int? uploadProgress;
  final bool showSenderName;
  final bool showReadStatus;
  final bool showMessageTime;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<Rect>? onLongPressWithRect;
  final VoidCallback? onRetry;
  final VoidCallback? onReEdit;
  final VoidCallback? onTapAvatar;
  final ValueChanged<String>? onTapLink;
  final VoidCallback? onTapQuote;
  final bool quoteRevoked;
  final Widget? Function(BuildContext context, Message message, bool isSelf)?
      customMessageBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);

    if (message.contentType == MessageType.typing) {
      return const SizedBox.shrink();
    }

    if (MessageFormatter.isNotification(message)) {
      final tip = MessageFormatter.formatNotification(message, isSelf: isSelf);
      if (tip.isEmpty) return const SizedBox.shrink();
      final showReEdit = onReEdit != null &&
          isSelf &&
          message.contentType == MessageType.revokeMessageNotification;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 24),
        child: Center(
          child: showReEdit
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tip,
                      style: TextStyle(
                        color: theme.secondaryTextColor,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: onReEdit,
                      child: Text(
                        '重新编辑',
                        style: TextStyle(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF7D90A9)
                              : const Color(0xFF576B95),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                )
              : Text(
                  tip,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: theme.secondaryTextColor,
                    fontSize: 12,
                  ),
                ),
        ),
      );
    }

    final contentWidget = _buildContent(context, theme);
    if (contentWidget == null) return const SizedBox.shrink();

    final maxBubbleWidth = MediaQuery.sizeOf(context).width * 0.7;
    final avatarWidget = WeChatAvatar(
      url: message.senderFaceUrl,
      name: message.senderNickname,
      size: 40,
    );
    final avatar = onTapAvatar != null
        ? GestureDetector(onTap: onTapAvatar, child: avatarWidget)
        : avatarWidget;

    final content = Builder(
      builder: (bubbleCtx) => GestureDetector(
        onTap: onTap,
        onLongPress: (onLongPressWithRect != null || onLongPress != null)
            ? () {
                if (onLongPressWithRect != null) {
                  final box = bubbleCtx.findRenderObject() as RenderBox?;
                  if (box != null && box.hasSize) {
                    onLongPressWithRect!(
                      box.localToGlobal(Offset.zero) & box.size,
                    );
                    return;
                  }
                }
                onLongPress?.call();
              }
            : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxBubbleWidth),
          child: contentWidget,
        ),
      ),
    );

    final senderName = message.senderNickname?.trim();
    final hasSenderName = showSenderName &&
        !isSelf &&
        senderName != null &&
        senderName.isNotEmpty;
    final clockTime =
        showMessageTime ? MessageFormatter.formatClockTime(message.sendTime) : '';
    final hasClockTime = clockTime.isNotEmpty;
    final forwardSource = MessageFormatter.parseForwardSource(message);
    final forwardLabel = forwardSource == null
        ? ''
        : (forwardSource.nickname.isNotEmpty
            ? '已转发自 ${forwardSource.nickname}'
            : '已转发');

    final bubbleColumn = (hasSenderName || hasClockTime || forwardSource != null)
        ? Column(
            crossAxisAlignment:
                isSelf ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasSenderName || hasClockTime)
                Padding(
                  padding: EdgeInsets.only(
                    left: isSelf ? 0 : 8,
                    right: isSelf ? 8 : 0,
                    bottom: 3,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hasSenderName)
                        Text(
                          senderName,
                          style: TextStyle(
                            color: theme.secondaryTextColor,
                            fontSize: 11,
                          ),
                        ),
                      if (hasSenderName && hasClockTime)
                        const SizedBox(width: 6),
                      if (hasClockTime)
                        Text(
                          clockTime,
                          style: TextStyle(
                            color: theme.secondaryTextColor,
                            fontSize: 10.5,
                          ),
                        ),
                    ],
                  ),
                ),
              if (forwardSource != null)
                Padding(
                  padding: EdgeInsets.only(
                    left: isSelf ? 0 : 8,
                    right: isSelf ? 8 : 0,
                    bottom: 2,
                  ),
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
                          forwardLabel,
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
                ),
              content,
            ],
          )
        : content;

    final statusIndicator = isSelf ? _buildStatus(theme) : null;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      color: isHighlighted
          ? theme.primaryColor.withValues(alpha: 0.14)
          : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisAlignment:
            isSelf ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isSelf) ...[
            avatar,
            const SizedBox(width: 4),
          ],
          if (statusIndicator != null) ...[
            Padding(
              padding: const EdgeInsets.only(right: 4, top: 10),
              child: statusIndicator,
            ),
          ],
          Flexible(child: bubbleColumn),
          if (isSelf) ...[
            const SizedBox(width: 4),
            avatar,
          ],
        ],
      ),
    );
  }

  Widget? _buildContent(BuildContext context, ChatThemeData theme) {
    switch (message.contentType) {
      case MessageType.picture:
        return _buildPicture(context, theme);
      case MessageType.video:
        return _buildVideo(theme);
      case MessageType.voice:
        return _buildVoice(theme);
      case MessageType.file:
        return _buildFileCard(theme);
      case MessageType.location:
        return _buildLocationCard(theme);
      case MessageType.card:
        return _buildContactCard(theme);
      case MessageType.merger:
        return _buildMergerCard(theme);
      case MessageType.quote:
        return _buildQuote(theme);
      case MessageType.customFace:
        return _buildFace(context, theme);
      case MessageType.advancedText:
        final advText = MessageFormatter.bubbleText(message);
        if (advText.trim().isEmpty) return null;
        return _textBox(theme, advText);
      case MessageType.custom:
      case MessageType.customMsgNotTriggerConversation:
        final built = customMessageBuilder?.call(context, message, isSelf);
        if (built != null) return built;
        final call = MessageFormatter.parseCallMessage(message);
        if (call != null) {
          return _buildCallBubble(theme, call);
        }
        final meeting = MessageFormatter.parseMeetingMessage(message);
        if (meeting != null) {
          return _buildMeetingCard(theme, meeting);
        }
        final voiceRoom = MessageFormatter.parseVoiceRoomMessage(message);
        if (voiceRoom != null) {
          return _buildVoiceRoomCard(theme, voiceRoom);
        }
        final customText = MessageFormatter.bubbleText(message);
        if (customText.trim().isEmpty) return null;
        return _textBox(theme, customText);
      default:
        final text = MessageFormatter.bubbleText(message);
        if (text.trim().isEmpty) return null;
        return _textBox(theme, text);
    }
  }

  Widget _buildFace(BuildContext context, ChatThemeData theme) {
    final url = MessageFormatter.parseFaceUrl(message.faceElem);
    if (url != null) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      return _mediaMargin(
        ClipRRect(
          borderRadius: BorderRadius.circular(theme.bubbleRadius),
          child: ExtendedImage.network(
            url,
            width: 120,
            height: 120,
            fit: BoxFit.contain,
            cache: true,
            cacheRawData: true,
            cacheWidth: (120 * dpr).round(),
            gaplessPlayback: true,
            loadStateChanged: (state) {
              if (state.extendedImageLoadState == LoadState.failed) {
                return _textBox(theme, '[表情]');
              }
              return null;
            },
          ),
        ),
      );
    }
    return _textBox(theme, '[表情]');
  }

  Widget _buildMeetingCard(
    ChatThemeData theme,
    ({
      String meetingID,
      String title,
      String creatorUserID,
      String? groupID,
      int startTime,
      String status,
    }) meeting,
  ) {
    final timeLabel = meeting.startTime > 0
        ? MessageFormatter.formatTime(
            meeting.startTime,
            showTimeForOlder: true,
          )
        : '进行中';
    return _cardShell(
      theme,
      width: 232,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFF10AEFF).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(
                    Icons.video_call_rounded,
                    color: Color(0xFF10AEFF),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        meeting.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.primaryTextColor,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        timeLabel,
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
          Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              '会议 · 点击加入',
              style: TextStyle(color: theme.primaryColor, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVoiceRoomCard(
    ChatThemeData theme,
    ({
      String roomID,
      String title,
      String creatorUserID,
      String? groupID,
      int startTime,
      String status,
    }) room,
  ) {
    final timeLabel = room.startTime > 0
        ? MessageFormatter.formatTime(
            room.startTime,
            showTimeForOlder: true,
          )
        : '进行中';
    return _cardShell(
      theme,
      width: 232,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFF07C160).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(
                    Icons.spatial_audio_off_rounded,
                    color: Color(0xFF07C160),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.primaryTextColor,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        timeLabel,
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
          Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              '语音房 · 点击加入',
              style: TextStyle(color: theme.primaryColor, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCallBubble(
    ChatThemeData theme,
    ({String state, String type, int duration}) call,
  ) {
    final isVideo = call.type == 'video';
    final label = MessageFormatter.formatCallPreview(call, isSelf: isSelf);
    final fg = isSelf ? theme.selfTextColor : theme.peerTextColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isSelf ? theme.selfBubbleColor : theme.peerBubbleColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isSelf) ...[
            Icon(
              isVideo ? Icons.videocam_outlined : Icons.phone_outlined,
              size: 18,
              color: fg,
            ),
            const SizedBox(width: 6),
          ],
          Text(label, style: TextStyle(color: fg, fontSize: 15)),
          if (isSelf) ...[
            const SizedBox(width: 6),
            Icon(
              isVideo ? Icons.videocam_outlined : Icons.phone_outlined,
              size: 18,
              color: fg,
            ),
          ],
        ],
      ),
    );
  }

  Widget? _buildQuote(ChatThemeData theme) {
    final text = message.quoteElem?.text ?? '';
    if (text.trim().isEmpty) return null;
    final quoted = message.quoteElem?.quoteMessage;
    final isRevoked = quoteRevoked ||
        quoted?.contentType == MessageType.revokeMessageNotification;
    final quotedNick = quoted?.senderNickname?.trim() ?? '';
    final quotedBody = isRevoked
        ? '[原消息已撤回]'
        : (quoted != null ? MessageFormatter.bubbleText(quoted) : '');
    final quoteLabel = [
      if (quotedNick.isNotEmpty) quotedNick,
      if (quotedBody.isNotEmpty) quotedBody,
    ].join('：');

    final previewBox = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.dividerColor.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        quoteLabel,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: theme.secondaryTextColor,
          fontSize: 12,
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          isSelf ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        _textBox(theme, text),
        if (quoteLabel.isNotEmpty) ...[
          const SizedBox(height: 4),
          Padding(
            padding: EdgeInsets.only(
              left: isSelf ? 0 : 6,
              right: isSelf ? 6 : 0,
            ),
            child: (!isRevoked && onTapQuote != null)
                ? GestureDetector(onTap: onTapQuote, child: previewBox)
                : previewBox,
          ),
        ],
      ],
    );
  }

  Widget _mediaMargin(Widget child) {
    return Padding(
      padding: EdgeInsets.only(left: isSelf ? 0 : 6, right: isSelf ? 6 : 0),
      child: child,
    );
  }

  static Size _computePictureSize(PictureElem? elem) {
    final w = (elem?.snapshotPicture?.width ?? elem?.sourcePicture?.width ?? 0)
        .toDouble();
    final h =
        (elem?.snapshotPicture?.height ?? elem?.sourcePicture?.height ?? 0)
            .toDouble();
    if (w <= 0 || h <= 0) {
      return const Size(160, 120);
    }

    const maxW = 180.0;
    const maxH = 240.0;
    const minSize = 80.0;

    final scaleW = maxW / w;
    final scaleH = maxH / h;
    final scale = (scaleW < scaleH ? scaleW : scaleH).clamp(0.0, 1.0);
    final displayW = (w * scale).clamp(minSize, maxW);
    final displayH = (h * scale).clamp(minSize, maxH);
    return Size(displayW, displayH);
  }

  Widget _buildPicture(BuildContext context, ChatThemeData theme) {
    final elem = message.pictureElem;
    final size = _computePictureSize(elem);
    final url = elem?.snapshotPicture?.url ?? elem?.sourcePicture?.url;
    final resolvedLocal = ImagePathResolver.resolveExisting(elem?.sourcePath);
    final hasUrl = url != null && url.isNotEmpty;
    final hasLocal = resolvedLocal != null;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (size.width * dpr).round();

    Widget? localImage;
    if (hasLocal) {
      localImage = ExtendedImage.file(
        File(resolvedLocal),
        width: size.width,
        height: size.height,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        clearMemoryCacheIfFailed: true,
        loadStateChanged: (state) {
          if (state.extendedImageLoadState == LoadState.failed) {
            state.imageProvider.evict();
            return _mediaPlaceholder(
              theme,
              Icons.broken_image_outlined,
              size.height,
            );
          }
          return null;
        },
      );
    }

    Widget image;
    if (hasUrl && hasLocal) {
      // Keep valid local preview visible while disk-cached remote loads.
      image = Stack(
        fit: StackFit.expand,
        children: [
          localImage!,
          ExtendedImage.network(
            url,
            width: size.width,
            height: size.height,
            fit: BoxFit.cover,
            cache: true,
            cacheRawData: true,
            cacheWidth: cacheWidth,
            gaplessPlayback: true,
            clearMemoryCacheIfFailed: true,
            timeLimit: const Duration(seconds: 6),
            retries: 1,
            timeRetry: const Duration(milliseconds: 500),
            loadStateChanged: (state) {
              if (state.extendedImageLoadState == LoadState.completed) {
                return null;
              }
              return const SizedBox.shrink();
            },
          ),
        ],
      );
    } else if (hasUrl) {
      image = ExtendedImage.network(
        url,
        width: size.width,
        height: size.height,
        fit: BoxFit.cover,
        cache: true,
        cacheRawData: true,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        clearMemoryCacheIfFailed: true,
        handleLoadingProgress: true,
        timeLimit: const Duration(seconds: 6),
        retries: 1,
        timeRetry: const Duration(milliseconds: 500),
        loadStateChanged: (state) {
          switch (state.extendedImageLoadState) {
            case LoadState.loading:
              final progress = state.loadingProgress;
              final ratio = progress?.expectedTotalBytes != null
                  ? progress!.cumulativeBytesLoaded /
                      progress.expectedTotalBytes!
                  : null;
              return ColoredBox(
                color: theme.dividerColor.withValues(alpha: 0.45),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      value: ratio,
                      color: theme.secondaryTextColor,
                    ),
                  ),
                ),
              );
            case LoadState.completed:
              return null;
            case LoadState.failed:
              state.imageProvider.evict();
              return _mediaPlaceholder(
                theme,
                Icons.broken_image_outlined,
                size.height,
              );
          }
        },
      );
    } else if (hasLocal) {
      image = localImage!;
    } else {
      image = _mediaPlaceholder(theme, Icons.image_outlined, size.height);
    }

    final radius = BorderRadius.circular(theme.bubbleRadius);
    final clipped = Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: theme.dividerColor, width: 0.5),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: message.status == MessageStatus.sending
            ? Stack(
                fit: StackFit.expand,
                children: [
                  image,
                  ColoredBox(
                    color: const Color(0x4D000000),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              value: uploadProgress != null
                                  ? (uploadProgress! / 100.0).clamp(0.0, 1.0)
                                  : null,
                              color: Colors.white,
                            ),
                          ),
                          if (uploadProgress != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              '$uploadProgress%',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : image,
      ),
    );

    final heroTag = message.clientMsgID;
    return _mediaMargin(
      (heroTag != null && heroTag.isNotEmpty)
          ? Hero(tag: heroTag, child: clipped)
          : clipped,
    );
  }

  Widget _buildVideo(ChatThemeData theme) {
    final elem = message.videoElem;
    final url = elem?.snapshotUrl;
    final resolvedLocal = ImagePathResolver.resolveExisting(elem?.snapshotPath);
    final hasUrl = url != null && url.isNotEmpty;
    final hasLocal = resolvedLocal != null;
    final duration = MessageFormatter.formatDuration(elem?.duration);
    final isSending = message.status == MessageStatus.sending;

    final Widget cover;
    if (hasLocal) {
      cover = Image.file(
        File(resolvedLocal),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => hasUrl
            ? Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const ColoredBox(
                  color: Color(0xFF222222),
                ),
              )
            : const ColoredBox(color: Color(0xFF222222)),
      );
    } else if (hasUrl) {
      cover = Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const ColoredBox(
          color: Color(0xFF222222),
        ),
      );
    } else {
      cover = const ColoredBox(color: Color(0xFF222222));
    }

    return _mediaMargin(
      ClipRRect(
        borderRadius: BorderRadius.circular(theme.bubbleRadius),
        child: SizedBox(
          width: 180,
          height: 120,
          child: Stack(
            fit: StackFit.expand,
            children: [
              cover,
              ColoredBox(
                color: isSending
                    ? const Color(0x4D000000)
                    : const Color(0x26000000),
              ),
              Center(
                child: isSending
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              value: uploadProgress != null
                                  ? (uploadProgress! / 100.0).clamp(0.0, 1.0)
                                  : null,
                              color: Colors.white,
                            ),
                          ),
                          if (uploadProgress != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              '$uploadProgress%',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      )
                    : Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white70, width: 1.5),
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
              ),
              if (duration.isNotEmpty)
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      duration,
                      style: const TextStyle(color: Colors.white, fontSize: 10),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVoice(ChatThemeData theme) {
    final secs = message.soundElem?.duration ?? 0;
    final label = secs > 0 ? '$secs"' : '语音';
    final extraWidth = (secs.clamp(0, 60) * 1.8);
    final textColor = isSelf ? theme.selfTextColor : theme.peerTextColor;

    final body = SizedBox(
      width: 64 + extraWidth,
      child: Row(
        mainAxisAlignment:
            isSelf ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: isSelf
            ? [
                Text(label, style: TextStyle(color: textColor, fontSize: 14)),
                const SizedBox(width: 6),
                _WeChatVoiceWave(
                  color: textColor,
                  isPlaying: isPlayingVoice,
                  pointLeft: true,
                ),
              ]
            : [
                _WeChatVoiceWave(
                  color: textColor,
                  isPlaying: isPlayingVoice,
                  pointLeft: false,
                ),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(color: textColor, fontSize: 14)),
              ],
      ),
    );

    return _tailedBubble(theme, body);
  }

  Widget _buildFileCard(ChatThemeData theme) {
    final elem = message.fileElem;
    final name = elem?.fileName?.trim().isNotEmpty == true
        ? elem!.fileName!
        : '未知文件';
    final size = MessageFormatter.formatFileSize(elem?.fileSize);

    return _cardShell(
      theme,
      width: 230,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 14,
                      height: 1.3,
                    ),
                  ),
                  if (size.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      size,
                      style: TextStyle(
                        color: theme.secondaryTextColor,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 42,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFFFF8F1F).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Icon(
                Icons.insert_drive_file_rounded,
                color: Color(0xFFFF8F1F),
                size: 26,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationCard(ChatThemeData theme) {
    final loc = MessageFormatter.parseLocation(message.locationElem?.description);

    return _cardShell(
      theme,
      width: 220,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: theme.primaryColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(
                Icons.location_on_rounded,
                color: theme.primaryColor,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    loc.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (loc.subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      loc.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.secondaryTextColor,
                        fontSize: 11,
                      ),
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

  Widget _buildContactCard(ChatThemeData theme) {
    final elem = message.cardElem;
    final nick = elem?.nickname?.trim() ?? '';
    final uid = elem?.userID?.trim() ?? '';
    final name = nick.isNotEmpty ? nick : (uid.isNotEmpty ? uid : '未知用户');

    return _cardShell(
      theme,
      width: 210,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Row(
              children: [
                WeChatAvatar(url: elem?.faceURL, name: name, size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              '个人名片',
              style: TextStyle(color: theme.secondaryTextColor, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMergerCard(ChatThemeData theme) {
    final elem = message.mergeElem;
    final title = elem?.title?.trim().isNotEmpty == true ? elem!.title! : '聊天记录';
    final abstracts = (elem?.abstractList ?? const <String>[]).take(3).toList();

    return _cardShell(
      theme,
      width: 230,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.primaryTextColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (abstracts.isNotEmpty) const SizedBox(height: 4),
                for (final line in abstracts)
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Text(
              '聊天记录',
              style: TextStyle(color: theme.secondaryTextColor, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardShell(
    ChatThemeData theme, {
    required double width,
    required Widget child,
  }) {
    return _mediaMargin(
      Container(
        width: width,
        decoration: BoxDecoration(
          color: theme.surfaceColor,
          borderRadius: BorderRadius.circular(theme.bubbleRadius),
          border: Border.all(color: theme.dividerColor, width: 0.5),
        ),
        child: child,
      ),
    );
  }

  Widget _mediaPlaceholder(ChatThemeData theme, IconData icon, double height) {
    final isBroken = icon == Icons.broken_image_outlined;
    return Container(
      height: height,
      color: theme.dividerColor.withValues(alpha: 0.45),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: theme.secondaryTextColor.withValues(alpha: 0.8),
              size: 36,
            ),
            if (isBroken) ...[
              const SizedBox(height: 6),
              Text(
                '图片加载失败',
                style: TextStyle(
                  color: theme.secondaryTextColor.withValues(alpha: 0.85),
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static final RegExp _urlRegex = RegExp(
    r'''https?://[^\s<>()\[\]{}"'，。；！？、）】]+''',
    caseSensitive: false,
  );

  Widget _textBox(ChatThemeData theme, String text) {
    final baseStyle = TextStyle(
      color: isSelf ? theme.selfTextColor : theme.peerTextColor,
      fontSize: 15,
      height: 1.35,
    );
    final mentionMap = _buildMentionMap();
    final lowerText = text.toLowerCase();
    final hasUrls = onTapLink != null && _urlRegex.hasMatch(text);
    final hasMentions =
        mentionMap.isNotEmpty && mentionMap.keys.any(lowerText.contains);
    if (!hasUrls && !hasMentions) {
      return _tailedBubble(theme, Text(text, style: baseStyle));
    }

    final patternParts = <String>[
      if (hasUrls) _urlRegex.pattern,
      if (hasMentions)
        ...((mentionMap.keys.toList()
              ..sort((a, b) => b.length.compareTo(a.length)))
            .map(RegExp.escape)),
    ];
    final combined = RegExp(patternParts.join('|'), caseSensitive: false);

    final segments = <({String text, TextStyle? style, String? url})>[];
    var cursor = 0;
    for (final match in combined.allMatches(text)) {
      if (match.start > cursor) {
        segments.add((
          text: text.substring(cursor, match.start),
          style: null,
          url: null,
        ));
      }
      final token = match.group(0)!;
      final mentionIsMe = hasMentions ? mentionMap[token.toLowerCase()] : null;
      if (mentionIsMe != null) {
        segments.add((
          text: token,
          style: baseStyle.copyWith(
            color: mentionIsMe
                ? (isSelf ? const Color(0xFF0A4D2A) : theme.dangerColor)
                : const Color(0xFF576B95),
            fontWeight: mentionIsMe ? FontWeight.w600 : FontWeight.w500,
          ),
          url: null,
        ));
      } else if (hasUrls && _urlRegex.hasMatch(token)) {
        segments.add((
          text: token,
          style: baseStyle.copyWith(
            color: const Color(0xFF576B95),
            decoration: TextDecoration.underline,
            decorationColor: const Color(0xFF576B95),
          ),
          url: token,
        ));
      } else {
        segments.add((text: token, style: null, url: null));
      }
      cursor = match.end;
    }
    if (cursor < text.length) {
      segments.add((text: text.substring(cursor), style: null, url: null));
    }
    return _tailedBubble(
      theme,
      _LinkableRichText(
        baseStyle: baseStyle,
        segments: segments,
        onTapLink: onTapLink,
      ),
    );
  }

  Map<String, bool> _buildMentionMap() {
    if (message.contentType != MessageType.atText) return const {};
    final selfId = OpenIM.iMManager.userID;
    final map = <String, bool>{};
    final atUsers = message.atTextElem?.atUsersInfo ?? const [];
    for (final u in atUsers) {
      final uid = u.atUserID;
      final nick = u.groupNickname?.trim();
      if (nick != null && nick.isNotEmpty) {
        map['@$nick'.toLowerCase()] = uid == selfId;
      } else if (uid != null && uid.isNotEmpty) {
        map['@$uid'.toLowerCase()] = uid == selfId;
      }
    }
    final atList = message.atTextElem?.atUserList ?? const [];
    if (atList.contains(OpenIM.iMManager.conversationManager.atAllTag)) {
      map['@所有人'] = false;
    }
    return map;
  }

  Widget _tailedBubble(ChatThemeData theme, Widget child) {
    final color = isSelf ? theme.selfBubbleColor : theme.peerBubbleColor;
    final tail = CustomPaint(
      size: const Size(6, 12),
      painter: _BubbleTailPainter(color: color, isSelf: isSelf),
    );

    final box = Flexible(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(theme.bubbleRadius),
        ),
        child: child,
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: isSelf
          ? [box, Padding(padding: const EdgeInsets.only(top: 14), child: tail)]
          : [Padding(padding: const EdgeInsets.only(top: 14), child: tail), box],
    );
  }

  Widget? _buildStatus(ChatThemeData theme) {
    switch (message.status) {
      case MessageStatus.sending:
        return SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 1.8,
            color: theme.secondaryTextColor,
          ),
        );
      case MessageStatus.failed:
        return GestureDetector(
          onTap: onRetry,
          child: Icon(
            Icons.error,
            size: 18,
            color: theme.dangerColor,
          ),
        );
      default:
        if (!showReadStatus) return null;
        if (message.contentType == MessageType.customMsgNotTriggerConversation ||
            MessageFormatter.parseCallMessage(message) != null) {
          return null;
        }
        final isRead = message.isRead ?? false;
        return Text(
          isRead ? '已读' : '未读',
          style: TextStyle(
            color: isRead ? theme.hintTextColor : theme.primaryColor,
            fontSize: 10,
          ),
        );
    }
  }
}

class _BubbleTailPainter extends CustomPainter {
  const _BubbleTailPainter({required this.color, required this.isSelf});

  final Color color;
  final bool isSelf;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final path = Path();
    if (isSelf) {
      path
        ..moveTo(0, 0)
        ..lineTo(size.width, size.height / 2)
        ..lineTo(0, size.height)
        ..close();
    } else {
      path
        ..moveTo(size.width, 0)
        ..lineTo(0, size.height / 2)
        ..lineTo(size.width, size.height)
        ..close();
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _BubbleTailPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.isSelf != isSelf;
  }
}

class _LinkableRichText extends StatefulWidget {
  const _LinkableRichText({
    required this.baseStyle,
    required this.segments,
    this.onTapLink,
  });

  final TextStyle baseStyle;
  final List<({String text, TextStyle? style, String? url})> segments;
  final ValueChanged<String>? onTapLink;

  @override
  State<_LinkableRichText> createState() => _LinkableRichTextState();
}

class _LinkableRichTextState extends State<_LinkableRichText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void initState() {
    super.initState();
    _rebuildRecognizers();
  }

  @override
  void didUpdateWidget(covariant _LinkableRichText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.segments != widget.segments ||
        oldWidget.onTapLink != widget.onTapLink) {
      _disposeRecognizers();
      _rebuildRecognizers();
    }
  }

  void _rebuildRecognizers() {
    for (final seg in widget.segments) {
      final url = seg.url;
      if (url != null && widget.onTapLink != null) {
        _recognizers.add(
          TapGestureRecognizer()..onTap = () => widget.onTapLink!(url),
        );
      }
    }
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var recIdx = 0;
    final children = <InlineSpan>[];
    for (final seg in widget.segments) {
      TapGestureRecognizer? recognizer;
      if (seg.url != null &&
          widget.onTapLink != null &&
          recIdx < _recognizers.length) {
        recognizer = _recognizers[recIdx++];
      }
      children.add(
        TextSpan(
          text: seg.text,
          style: seg.style,
          recognizer: recognizer,
        ),
      );
    }
    return Text.rich(TextSpan(style: widget.baseStyle, children: children));
  }
}

/// WeChat-style 3-arc voice wave icon that animates 1 -> 2 -> 3 arcs while playing.
class _WeChatVoiceWave extends StatefulWidget {
  const _WeChatVoiceWave({
    required this.color,
    required this.isPlaying,
    required this.pointLeft,
  });

  final Color color;
  final bool isPlaying;
  final bool pointLeft;

  @override
  State<_WeChatVoiceWave> createState() => _WeChatVoiceWaveState();
}

class _WeChatVoiceWaveState extends State<_WeChatVoiceWave> {
  Timer? _timer;
  int _phase = 3;

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying) _start();
  }

  @override
  void didUpdateWidget(covariant _WeChatVoiceWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !oldWidget.isPlaying) {
      _start();
    } else if (!widget.isPlaying && oldWidget.isPlaying) {
      _stop();
    }
  }

  void _start() {
    _timer?.cancel();
    _phase = 1;
    _timer = Timer.periodic(const Duration(milliseconds: 350), (_) {
      if (!mounted) return;
      setState(() => _phase = (_phase % 3) + 1);
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    if (_phase != 3 && mounted) {
      setState(() => _phase = 3);
    } else {
      _phase = 3;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 18,
      height: 18,
      child: CustomPaint(
        painter: _WeChatVoiceWavePainter(
          color: widget.color,
          visibleArcs: widget.isPlaying ? _phase : 3,
          pointLeft: widget.pointLeft,
        ),
      ),
    );
  }
}

class _WeChatVoiceWavePainter extends CustomPainter {
  const _WeChatVoiceWavePainter({
    required this.color,
    required this.visibleArcs,
    required this.pointLeft,
  });

  final Color color;
  final int visibleArcs;
  final bool pointLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = pointLeft ? size.width - 2.0 : 2.0;
    final cy = size.height / 2;
    final center = Offset(cx, cy);
    final sweep = math.pi * 0.56;
    final startAngle =
        pointLeft ? (math.pi - sweep / 2) : (-sweep / 2);

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    if (visibleArcs >= 1) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: 3.0),
        startAngle,
        sweep,
        true,
        fillPaint,
      );
    }
    if (visibleArcs >= 2) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: 7.0),
        startAngle,
        sweep,
        false,
        strokePaint,
      );
    }
    if (visibleArcs >= 3) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: 11.2),
        startAngle,
        sweep,
        false,
        strokePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WeChatVoiceWavePainter old) =>
      old.color != color ||
      old.visibleArcs != visibleArcs ||
      old.pointLeft != pointLeft;
}
