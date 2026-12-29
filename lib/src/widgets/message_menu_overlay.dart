import 'package:flutter/material.dart';

import 'wechat_icon.dart';

/// A single action item displayed inside the WeChat-style dark floating menu.
class MessageMenuAction {
  const MessageMenuAction({
    this.icon,
    this.svgIcon,
    required this.label,
    required this.onTap,
  });

  final IconData? icon;
  final String? svgIcon;
  final String label;
  final VoidCallback onTap;
}

/// Shows a WeChat iOS-style dark floating popover menu anchored to [anchorRect].
/// Returns an idempotent dismiss callback that safely removes the overlay.
VoidCallback showWeChatMessageMenu({
  required BuildContext context,
  required Rect anchorRect,
  required List<MessageMenuAction> actions,
  required bool isSelf,
  VoidCallback? onDismiss,
}) {
  late final OverlayEntry entry;
  var removed = false;

  void close() {
    if (removed) return;
    removed = true;
    entry.remove();
    onDismiss?.call();
  }

  entry = OverlayEntry(
    builder: (overlayCtx) => _WeChatMenuOverlay(
      anchorRect: anchorRect,
      actions: actions,
      isSelf: isSelf,
      onClose: close,
    ),
  );

  Overlay.of(context, rootOverlay: true).insert(entry);
  return close;
}

class _WeChatMenuOverlay extends StatelessWidget {
  const _WeChatMenuOverlay({
    required this.anchorRect,
    required this.actions,
    required this.isSelf,
    required this.onClose,
  });

  final Rect anchorRect;
  final List<MessageMenuAction> actions;
  final bool isSelf;
  final VoidCallback onClose;

  static const int _maxPerRow = 5;
  static const double _itemWidth = 60;
  static const double _itemHeight = 60;
  static const double _hPadding = 6;
  static const double _vPadding = 4;
  static const double _arrowWidth = 14;
  static const double _arrowHeight = 7;
  static const double _screenMargin = 12;
  static const Color _bgColor = Color(0xF04C4C4C);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenW = media.size.width;
    final screenH = media.size.height;

    final cols = actions.length < _maxPerRow ? actions.length : _maxPerRow;
    final rows = (actions.length / _maxPerRow).ceil();
    final dividerHeight = rows > 1 ? 0.5 * (rows - 1) : 0.0;
    final cardWidth =
        (cols * _itemWidth + _hPadding * 2).clamp(0.0, screenW - _screenMargin * 2);
    final cardHeight = rows * _itemHeight + _vPadding * 2 + dividerHeight;

    final topLimit = media.padding.top + kToolbarHeight + 8;
    final bottomLimit = screenH - media.padding.bottom - 16;

    final canShowAbove = anchorRect.top - cardHeight - _arrowHeight - 6 >= topLimit;
    final showAbove = canShowAbove ||
        (anchorRect.bottom + cardHeight + _arrowHeight + 6 > bottomLimit &&
            anchorRect.top - topLimit >= bottomLimit - anchorRect.bottom);

    final maxTop =
        (bottomLimit - cardHeight - _arrowHeight) < topLimit
            ? topLimit
            : (bottomLimit - cardHeight - _arrowHeight);
    final top = showAbove
        ? (anchorRect.top - cardHeight - _arrowHeight - 6)
            .clamp(topLimit, maxTop)
        : (anchorRect.bottom + 6).clamp(topLimit, maxTop);

    final preferredLeft = isSelf
        ? anchorRect.right - cardWidth
        : anchorRect.left;
    final left = preferredLeft.clamp(
      _screenMargin,
      screenW - cardWidth - _screenMargin,
    );

    final targetCenterX = anchorRect.left + anchorRect.width / 2;
    final arrowX = (targetCenterX - left).clamp(18.0, cardWidth - 18.0);

    final rowWidgets = <Widget>[];
    for (var r = 0; r < rows; r++) {
      final start = r * _maxPerRow;
      final end = (start + _maxPerRow).clamp(0, actions.length);
      final slice = actions.sublist(start, end);
      if (r > 0) {
        rowWidgets.add(
          Container(
            height: 0.5,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            color: Colors.white.withValues(alpha: 0.12),
          ),
        );
      }
      rowWidgets.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: slice
              .map(
                (action) => _MenuGridItem(
                  width: _itemWidth,
                  height: _itemHeight,
                  action: action,
                  onTap: () {
                    onClose();
                    action.onTap();
                  },
                ),
              )
              .toList(),
        ),
      );
    }

    final card = Container(
      width: cardWidth,
      padding: const EdgeInsets.symmetric(
        horizontal: _hPadding,
        vertical: _vPadding,
      ),
      decoration: BoxDecoration(
        color: _bgColor,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rowWidgets,
      ),
    );

    final arrow = SizedBox(
      width: cardWidth,
      height: _arrowHeight,
      child: CustomPaint(
        painter: _MenuArrowPainter(
          color: _bgColor,
          arrowX: arrowX,
          arrowWidth: _arrowWidth,
          pointDown: showAbove,
        ),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: onClose,
            onPanStart: (_) => onClose(),
          ),
        ),
        Positioned(
          left: left,
          top: top,
          child: Material(
            color: Colors.transparent,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              builder: (_, t, child) => Opacity(
                opacity: t,
                child: Transform.scale(
                  scale: 0.92 + 0.08 * t,
                  alignment: Alignment(
                    ((arrowX / cardWidth) * 2 - 1).clamp(-1.0, 1.0),
                    showAbove ? 1.0 : -1.0,
                  ),
                  child: child,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: showAbove ? [card, arrow] : [arrow, card],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuGridItem extends StatelessWidget {
  const _MenuGridItem({
    required this.width,
    required this.height,
    required this.action,
    required this.onTap,
  });

  final double width;
  final double height;
  final MessageMenuAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        splashColor: Colors.white.withValues(alpha: 0.14),
        highlightColor: Colors.white.withValues(alpha: 0.10),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            action.svgIcon != null
                ? WeChatIcon(action.svgIcon!, size: 22, color: Colors.white)
                : Icon(action.icon, size: 22, color: Colors.white),
            const SizedBox(height: 5),
            Text(
              action.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                height: 1.1,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuArrowPainter extends CustomPainter {
  const _MenuArrowPainter({
    required this.color,
    required this.arrowX,
    required this.arrowWidth,
    required this.pointDown,
  });

  final Color color;
  final double arrowX;
  final double arrowWidth;
  final bool pointDown;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final half = arrowWidth / 2;
    final path = Path();
    if (pointDown) {
      path
        ..moveTo(arrowX - half, 0)
        ..lineTo(arrowX, size.height)
        ..lineTo(arrowX + half, 0)
        ..close();
    } else {
      path
        ..moveTo(arrowX - half, size.height)
        ..lineTo(arrowX, 0)
        ..lineTo(arrowX + half, size.height)
        ..close();
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _MenuArrowPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.arrowX != arrowX ||
      oldDelegate.arrowWidth != arrowWidth ||
      oldDelegate.pointDown != pointDown;
}
