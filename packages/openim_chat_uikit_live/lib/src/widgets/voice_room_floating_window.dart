import 'package:flutter/material.dart';

import '../controllers/voice_room_controller.dart';

/// Draggable WeChat-style in-app floating pill shown when [VoiceRoomPage]
/// is minimized while keeping the LiveKit voice room connected.
class VoiceRoomFloatingWindow {
  VoiceRoomFloatingWindow._();

  static OverlayEntry? _entry;
  static String? _activeRoomID;

  static bool get isShowing => _entry != null;
  static String? get activeRoomID => _activeRoomID;

  /// Inserts the floating mini-window into the root [Overlay]. Calling this
  /// while already visible replaces the existing window.
  static void show(
    BuildContext context, {
    required VoiceRoomController controller,
    required VoidCallback onTapRestore,
  }) {
    hide();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _activeRoomID = controller.roomInfo.roomID;

    final entry = OverlayEntry(
      builder: (_) => _FloatingVoiceRoomOverlay(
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
    _activeRoomID = null;
    _entry?.remove();
    _entry = null;
  }
}

class _FloatingVoiceRoomOverlay extends StatefulWidget {
  const _FloatingVoiceRoomOverlay({
    required this.controller,
    required this.onTapRestore,
  });

  final VoiceRoomController controller;
  final VoidCallback onTapRestore;

  @override
  State<_FloatingVoiceRoomOverlay> createState() =>
      _FloatingVoiceRoomOverlayState();
}

class _FloatingVoiceRoomOverlayState extends State<_FloatingVoiceRoomOverlay> {
  static const double _edgeMargin = 12;
  static const double _cardSize = 74;

  Offset? _position;
  Offset? _dragStartFinger;
  Offset? _dragStartPos;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final minX = media.padding.left + _edgeMargin;
    final maxX =
        (media.size.width - media.padding.right - _edgeMargin - _cardSize)
            .clamp(minX, double.infinity);
    final minY = media.padding.top + 56;
    final maxY =
        (media.size.height - media.padding.bottom - 88 - _cardSize)
            .clamp(minY, double.infinity);

    final pos = _position ?? Offset(maxX, minY + 12);

    final card = Material(
      color: isDark ? const Color(0xFF1F272E) : Colors.white,
      elevation: 8,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(14),
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final c = widget.controller;
          final anySpeaking = c.participants.any((p) => p.isSpeaking);
          final label = c.isConnecting ? '连接中' : c.formattedDuration;
          const accent = Color(0xFF07C160);
          return Container(
            width: _cardSize,
            height: _cardSize,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: anySpeaking
                    ? accent.withValues(alpha: 0.7)
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06)),
                width: anySpeaking ? 1.5 : 0.8,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.spatial_audio_off_rounded,
                  color: accent,
                  size: 26,
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  style: const TextStyle(
                    color: accent,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    final gesture = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTapRestore,
      onPanStart: (details) {
        setState(() {
          _isDragging = true;
          _dragStartFinger = details.globalPosition;
          _dragStartPos = pos;
        });
      },
      onPanUpdate: (details) {
        final startFinger = _dragStartFinger;
        final startPos = _dragStartPos;
        if (startFinger == null || startPos == null) return;
        final next = startPos + (details.globalPosition - startFinger);
        setState(() {
          _position = Offset(
            next.dx.clamp(minX, maxX),
            next.dy.clamp(minY, maxY),
          );
        });
      },
      onPanEnd: (_) {
        final cur = _position ?? pos;
        final snapLeft = (cur.dx + _cardSize / 2) < media.size.width / 2;
        setState(() {
          _isDragging = false;
          _dragStartFinger = null;
          _dragStartPos = null;
          _position = Offset(snapLeft ? minX : maxX, cur.dy.clamp(minY, maxY));
        });
      },
      onPanCancel: () {
        setState(() {
          _isDragging = false;
          _dragStartFinger = null;
          _dragStartPos = null;
        });
      },
      child: card,
    );

    if (_isDragging) {
      return Positioned(
        left: pos.dx,
        top: pos.dy,
        child: gesture,
      );
    }
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      left: pos.dx,
      top: pos.dy,
      child: gesture,
    );
  }
}
