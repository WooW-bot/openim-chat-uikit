import 'dart:async';

import 'package:flutter/material.dart';

OverlayEntry? _activeToastEntry;
Timer? _activeToastTimer;

/// Shows a lightweight WeChat-style centered floating toast HUD without
/// blocking input bars or underlying interactions.
void showWeChatToast(
  BuildContext context,
  String message, {
  IconData? icon,
  Duration duration = const Duration(seconds: 2),
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  _activeToastTimer?.cancel();
  _activeToastEntry?.remove();
  _activeToastEntry = null;

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _WeChatToastWidget(
      message: message,
      icon: icon,
      duration: duration,
    ),
  );
  _activeToastEntry = entry;
  overlay.insert(entry);

  _activeToastTimer = Timer(duration, () {
    if (_activeToastEntry == entry) {
      entry.remove();
      _activeToastEntry = null;
    }
  });
}

class _WeChatToastWidget extends StatefulWidget {
  const _WeChatToastWidget({
    required this.message,
    required this.duration,
    this.icon,
  });

  final String message;
  final IconData? icon;
  final Duration duration;

  @override
  State<_WeChatToastWidget> createState() => _WeChatToastWidgetState();
}

class _WeChatToastWidgetState extends State<_WeChatToastWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  )..forward();

  Timer? _fadeOutTimer;

  @override
  void initState() {
    super.initState();
    final fadeDelay = widget.duration - const Duration(milliseconds: 160);
    if (fadeDelay > Duration.zero) {
      _fadeOutTimer = Timer(fadeDelay, () {
        if (mounted) _controller.reverse();
      });
    }
  }

  @override
  void dispose() {
    _fadeOutTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Material(
        color: Colors.transparent,
        child: Center(
          child: FadeTransition(
            opacity: CurvedAnimation(
              parent: _controller,
              curve: Curves.easeOut,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xCC111111),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.icon != null) ...[
                      Icon(widget.icon, color: Colors.white, size: 28),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      widget.message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
