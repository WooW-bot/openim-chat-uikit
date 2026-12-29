import 'dart:io';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/image_path_resolver.dart';

/// Data model for one image entry inside [ImageViewerPage].
@immutable
class ImageViewerItem {
  const ImageViewerItem({
    required this.url,
    this.thumbnailUrl,
    this.localPath,
    this.heroTag,
  });

  final String url;
  final String? thumbnailUrl;
  final String? localPath;
  final String? heroTag;
}

/// Full-screen WeChat-style image gallery with:
/// - left/right swipe across multiple images ([ExtendedImageGesturePageView])
/// - pinch-to-zoom & smooth double-tap zoom/reset
/// - vertical drag-down to dismiss ([ExtendedImageSlidePage])
/// - [Hero] transition matching [MessageBubble]
/// - local file priority with automatic fallback to remote URL on failure
/// - progressive thumbnail preview while the full-resolution image loads
/// - optional [onSaveImage] hook for host-provided gallery saving
class ImageViewerPage extends StatefulWidget {
  const ImageViewerPage({
    super.key,
    required this.items,
    this.initialIndex = 0,
    this.onSaveImage,
  });

  final List<ImageViewerItem> items;
  final int initialIndex;
  final ValueChanged<ImageViewerItem>? onSaveImage;

  /// Opens a single image (kept for simple callers).
  static Future<void> open(
    BuildContext context,
    String url, {
    String? thumbnailUrl,
    String? localPath,
    String? heroTag,
    ValueChanged<ImageViewerItem>? onSaveImage,
  }) {
    return openGallery(
      context,
      items: [
        ImageViewerItem(
          url: url,
          thumbnailUrl: thumbnailUrl,
          localPath: localPath,
          heroTag: heroTag,
        ),
      ],
      initialIndex: 0,
      onSaveImage: onSaveImage,
    );
  }

  /// Opens a swipeable multi-image gallery.
  static Future<void> openGallery(
    BuildContext context, {
    required List<ImageViewerItem> items,
    int initialIndex = 0,
    ValueChanged<ImageViewerItem>? onSaveImage,
  }) {
    if (items.isEmpty) return Future.value();
    final safeIndex = initialIndex.clamp(0, items.length - 1);
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        pageBuilder: (_, __, ___) => ImageViewerPage(
          items: items,
          initialIndex: safeIndex,
          onSaveImage: onSaveImage,
        ),
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  @override
  State<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<ImageViewerPage>
    with SingleTickerProviderStateMixin {
  late final ExtendedPageController _pageController;
  late final AnimationController _doubleTapController;
  Animation<double>? _doubleTapAnimation;
  VoidCallback? _doubleTapListener;
  late int _currentIndex;
  final GlobalKey<ExtendedImageSlidePageState> _slidePageKey =
      GlobalKey<ExtendedImageSlidePageState>();

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _currentIndex = widget.initialIndex.clamp(0, widget.items.length - 1);
    _pageController = ExtendedPageController(
      initialPage: _currentIndex,
      pageSpacing: 24,
    );
    _doubleTapController = AnimationController(
      duration: const Duration(milliseconds: 180),
      vsync: this,
    );
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (_doubleTapListener != null) {
      _doubleTapAnimation?.removeListener(_doubleTapListener!);
    }
    _doubleTapController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _handleDoubleTap(ExtendedImageGestureState state) {
    final pointerDownPosition = state.pointerDownPosition;
    final begin = state.gestureDetails?.totalScale ?? 1.0;
    final end = begin > 1.2 ? 1.0 : 2.5;

    if (_doubleTapListener != null) {
      _doubleTapAnimation?.removeListener(_doubleTapListener!);
    }
    _doubleTapController
      ..stop()
      ..reset();

    _doubleTapAnimation = _doubleTapController.drive(
      Tween<double>(begin: begin, end: end).chain(
        CurveTween(curve: Curves.easeOutCubic),
      ),
    );
    _doubleTapListener = () {
      state.handleDoubleTap(
        scale: _doubleTapAnimation!.value,
        doubleTapPosition: pointerDownPosition,
      );
    };
    _doubleTapAnimation!.addListener(_doubleTapListener!);
    _doubleTapController.forward();
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (screenW * dpr).round();
    final currentItem = widget.items[_currentIndex];

    return ExtendedImageSlidePage(
      key: _slidePageKey,
      slideAxis: SlideAxis.vertical,
      slidePageBackgroundHandler: (offset, pageSize) =>
          defaultSlidePageBackgroundHandler(
        color: Colors.black,
        offset: offset,
        pageSize: pageSize,
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => Navigator.of(context).pop(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExtendedImageGesturePageView.builder(
                controller: _pageController,
                itemCount: widget.items.length,
                onPageChanged: (index) {
                  setState(() => _currentIndex = index);
                },
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  final image = _buildItemImage(item, cacheWidth);
                  if (item.heroTag != null && item.heroTag!.isNotEmpty) {
                    return Hero(tag: item.heroTag!, child: image);
                  }
                  return image;
                },
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Row(
                      children: [
                        _ViewerCircleButton(
                          icon: Icons.close_rounded,
                          tooltip: '关闭',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const Spacer(),
                        if (widget.items.length > 1)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x73000000),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              '${_currentIndex + 1} / ${widget.items.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        const Spacer(),
                        if (widget.onSaveImage != null)
                          _ViewerCircleButton(
                            icon: Icons.download_rounded,
                            tooltip: '保存图片',
                            onPressed: () => widget.onSaveImage!(currentItem),
                          )
                        else
                          const SizedBox(width: 40),
                      ],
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

  GestureConfig _gestureConfig(ExtendedImageState state) {
    return GestureConfig(
      inPageView: widget.items.length > 1,
      initialScale: 1.0,
      minScale: 0.8,
      maxScale: 5.0,
      animationMaxScale: 6.0,
      initialAlignment: InitialAlignment.center,
    );
  }

  Widget _buildNetworkImage(ImageViewerItem item, int cacheWidth) {
    final hasUrl = item.url.isNotEmpty;
    if (!hasUrl) {
      return const Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: Colors.white54,
          size: 48,
        ),
      );
    }

    final thumbUrl = item.thumbnailUrl?.trim();
    final hasDistinctThumb =
        thumbUrl != null && thumbUrl.isNotEmpty && thumbUrl != item.url;

    return ExtendedImage.network(
      item.url,
      fit: BoxFit.contain,
      mode: ExtendedImageMode.gesture,
      enableSlideOutPage: true,
      cache: true,
      cacheRawData: true,
      timeLimit: const Duration(seconds: 8),
      retries: 1,
      timeRetry: const Duration(milliseconds: 500),
      cacheWidth: cacheWidth,
      clearMemoryCacheIfFailed: true,
      handleLoadingProgress: true,
      initGestureConfigHandler: _gestureConfig,
      onDoubleTap: _handleDoubleTap,
      loadStateChanged: (ExtendedImageState state) {
        switch (state.extendedImageLoadState) {
          case LoadState.loading:
            final chunk = state.loadingProgress;
            final ratio = chunk?.expectedTotalBytes != null
                ? chunk!.cumulativeBytesLoaded / chunk.expectedTotalBytes!
                : null;
            final spinner = Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: ratio,
                color: Colors.white,
              ),
            );
            if (!hasDistinctThumb) return spinner;
            return Stack(
              fit: StackFit.expand,
              children: [
                ExtendedImage.network(
                  thumbUrl,
                  fit: BoxFit.contain,
                  cache: true,
                  cacheRawData: true,
                  gaplessPlayback: true,
                  loadStateChanged: (thumbState) {
                    if (thumbState.extendedImageLoadState ==
                        LoadState.completed) {
                      return null;
                    }
                    return const SizedBox.shrink();
                  },
                ),
                spinner,
              ],
            );
          case LoadState.completed:
            return null;
          case LoadState.failed:
            state.imageProvider.evict();
            return const Center(
              child: Icon(
                Icons.broken_image_outlined,
                color: Colors.white54,
                size: 48,
              ),
            );
        }
      },
    );
  }

  Widget _buildItemImage(ImageViewerItem item, int cacheWidth) {
    final resolvedLocal = ImagePathResolver.resolveExisting(item.localPath);
    if (resolvedLocal != null) {
      return ExtendedImage.file(
        File(resolvedLocal),
        fit: BoxFit.contain,
        mode: ExtendedImageMode.gesture,
        enableSlideOutPage: true,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        clearMemoryCacheIfFailed: true,
        initGestureConfigHandler: _gestureConfig,
        onDoubleTap: _handleDoubleTap,
        loadStateChanged: (ExtendedImageState state) {
          if (state.extendedImageLoadState == LoadState.failed) {
            state.imageProvider.evict();
            return _buildNetworkImage(item, cacheWidth);
          }
          return null;
        },
      );
    }

    return _buildNetworkImage(item, cacheWidth);
  }
}

class _ViewerCircleButton extends StatelessWidget {
  const _ViewerCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x73000000),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon, color: Colors.white, size: 22),
        onPressed: onPressed,
      ),
    );
  }
}
