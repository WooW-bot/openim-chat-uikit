import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

import '../controllers/call_controller.dart';
import '../models/call_models.dart';

/// Draggable WeChat-style in-app floating call window shown when [CallPage]
/// is minimized.
class CallFloatingWindow {
  CallFloatingWindow._();

  static OverlayEntry? _entry;
  static CallController? _controller;
  static VoidCallback? _stateListener;

  static bool get isShowing => _entry != null;

  /// Inserts the floating mini-window into the root [Overlay]. Calling this
  /// while already visible replaces the existing window.
  static void show(
    BuildContext context, {
    required CallController controller,
    required VoidCallback onTapRestore,
  }) {
    hide();
    if (controller.state == CallState.ended ||
        controller.state == CallState.idle) {
      return;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _controller = controller;
    void listener() {
      if (controller.state == CallState.ended ||
          controller.state == CallState.idle) {
        hide();
      }
    }

    _stateListener = listener;
    controller.addListener(listener);

    final entry = OverlayEntry(
      builder: (_) => _FloatingCallOverlay(
        controller: controller,
        onTapRestore: () {
          hide();
          onTapRestore();
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  /// Removes the floating mini-window if currently visible.
  static void hide() {
    if (_controller != null && _stateListener != null) {
      _controller!.removeListener(_stateListener!);
    }
    _controller = null;
    _stateListener = null;
    _entry?.remove();
    _entry = null;
  }
}

class _FloatingCallOverlay extends StatefulWidget {
  const _FloatingCallOverlay({
    required this.controller,
    required this.onTapRestore,
  });

  final CallController controller;
  final VoidCallback onTapRestore;

  @override
  State<_FloatingCallOverlay> createState() => _FloatingCallOverlayState();
}

class _FloatingCallOverlayState extends State<_FloatingCallOverlay> {
  static const double _edgeMargin = 12;

  Offset? _position;
  Offset? _dragStartFinger;
  Offset? _dragStartPos;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isVideo = widget.controller.callType == CallType.video;
    final cardWidth = isVideo ? 96.0 : 74.0;
    final cardHeight = isVideo ? 136.0 : 74.0;
    final minX = media.padding.left + _edgeMargin;
    final maxX =
        (media.size.width - media.padding.right - _edgeMargin - cardWidth)
            .clamp(minX, double.infinity);
    final minY = media.padding.top + 56;
    final maxY =
        (media.size.height - media.padding.bottom - 88 - cardHeight)
            .clamp(minY, double.infinity);

    final pos = _position ?? Offset(maxX, minY + 12);

    final card = Material(
      color: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black38,
      borderRadius: BorderRadius.circular(isVideo ? 10 : 12),
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final c = widget.controller;
          final label = switch (c.state) {
            CallState.connected => c.formattedDuration,
            CallState.connecting => '连接中',
            CallState.incoming => '来电',
            _ => '等待中',
          };
          if (isVideo) {
            final showRemote =
                c.remoteVideoTrack != null && !c.remoteVideoMuted;
            return ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: cardWidth,
                height: cardHeight,
                color: const Color(0xFF1F2125),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (showRemote)
                      VideoTrackRenderer(
                        c.remoteVideoTrack!,
                        fit: VideoViewFit.cover,
                      )
                    else
                      Center(
                        child: WeChatAvatar(
                          url: c.peerAvatar,
                          name: c.peerName,
                          size: 46,
                          radius: 8,
                        ),
                      ),
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return Container(
            width: cardWidth,
            height: cardHeight,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFFE5E5E5),
                width: 0.5,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.call_rounded,
                  color: Color(0xFF07C160),
                  size: 28,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFF07C160),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    return AnimatedPositioned(
      duration: _isDragging
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      left: pos.dx.clamp(minX, maxX),
      top: pos.dy.clamp(minY, maxY),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTapRestore,
        onPanStart: (details) {
          _isDragging = true;
          _dragStartFinger = details.globalPosition;
          _dragStartPos = pos;
        },
        onPanUpdate: (details) {
          final startFinger = _dragStartFinger;
          final startPos = _dragStartPos;
          if (startFinger == null || startPos == null) return;
          final delta = details.globalPosition - startFinger;
          setState(() {
            _position = Offset(
              (startPos.dx + delta.dx).clamp(minX, maxX),
              (startPos.dy + delta.dy).clamp(minY, maxY),
            );
          });
        },
        onPanEnd: (_) {
          final current = _position ?? pos;
          final midX = (minX + maxX) / 2;
          setState(() {
            _isDragging = false;
            _dragStartFinger = null;
            _dragStartPos = null;
            _position = Offset(
              current.dx < midX ? minX : maxX,
              current.dy.clamp(minY, maxY),
            );
          });
        },
        onPanCancel: () {
          if (_isDragging) {
            setState(() {
              _isDragging = false;
              _dragStartFinger = null;
              _dragStartPos = null;
            });
          }
        },
        child: card,
      ),
    );
  }
}
