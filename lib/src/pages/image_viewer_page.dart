import 'dart:io';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';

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
/// - pinch-to-zoom
/// - vertical drag-down to dismiss ([ExtendedImageSlidePage])
/// - [Hero] transition matching [MessageBubble]
/// - disk caching via `extended_image` + local file priority
class ImageViewerPage extends StatefulWidget {
  const ImageViewerPage({
    super.key,
    required this.items,
    this.initialIndex = 0,
  });

  final List<ImageViewerItem> items;
  final int initialIndex;

  /// Opens a single image (kept for simple callers).
  static Future<void> open(
    BuildContext context,
    String url, {
    String? localPath,
    String? heroTag,
  }) {
    return openGallery(
      context,
      items: [
        ImageViewerItem(url: url, localPath: localPath, heroTag: heroTag),
      ],
      initialIndex: 0,
    );
  }

  /// Opens a swipeable multi-image gallery.
  static Future<void> openGallery(
    BuildContext context, {
    required List<ImageViewerItem> items,
    int initialIndex = 0,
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

class _ImageViewerPageState extends State<ImageViewerPage> {
  late final ExtendedPageController _pageController;
  late int _currentIndex;
  final GlobalKey<ExtendedImageSlidePageState> _slidePageKey =
      GlobalKey<ExtendedImageSlidePageState>();

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.items.length - 1);
    _pageController = ExtendedPageController(
      initialPage: _currentIndex,
      pageSpacing: 24,
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (screenW * dpr).round();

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
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (widget.items.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Text(
                            '${_currentIndex + 1} / ${widget.items.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        )
                      else
                        const SizedBox.shrink(),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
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
        initGestureConfigHandler: _gestureConfig,
      );
    }

    return ExtendedImage.network(
      item.url,
      fit: BoxFit.contain,
      mode: ExtendedImageMode.gesture,
      enableSlideOutPage: true,
      cache: true,
      cacheRawData: true,
      cacheWidth: cacheWidth,
      clearMemoryCacheIfFailed: true,
      handleLoadingProgress: true,
      initGestureConfigHandler: _gestureConfig,
      loadStateChanged: (ExtendedImageState state) {
        switch (state.extendedImageLoadState) {
          case LoadState.loading:
            final chunk = state.loadingProgress;
            final ratio = chunk?.expectedTotalBytes != null
                ? chunk!.cumulativeBytesLoaded / chunk.expectedTotalBytes!
                : null;
            return Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: ratio,
                color: Colors.white,
              ),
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
}
