import 'package:flutter/material.dart';

import '../theme/chat_theme.dart';

/// WeChat-style rounded-rectangle avatar.
///
/// Renders [placeholder] when provided, otherwise falls back to a neutral
/// WeChat-style silhouette icon ([Icons.group] when [isGroup] is true,
/// [Icons.person] otherwise).
class WeChatAvatar extends StatelessWidget {
  const WeChatAvatar({
    super.key,
    this.url,
    this.name,
    this.size = 44,
    this.radius,
    this.isGroup = false,
    this.placeholder,
  });

  final String? url;
  final String? name;
  final double size;
  final double? radius;
  final bool isGroup;
  final Widget? placeholder;

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final effectiveRadius = radius ?? theme.avatarRadius;
    final cleanUrl = url?.trim();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ClipRRect(
      borderRadius: BorderRadius.circular(effectiveRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            placeholder ?? _defaultPlaceholder(isDark),
            if (cleanUrl != null && cleanUrl.isNotEmpty)
              Image.network(
                cleanUrl,
                fit: BoxFit.cover,
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded) return child;
                  return AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: const Duration(milliseconds: 180),
                    child: child,
                  );
                },
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _defaultPlaceholder(bool isDark) {
    return ColoredBox(
      color: isDark ? const Color(0xFF3A3A3A) : const Color(0xFFD8D8D8),
      child: Icon(
        isGroup ? Icons.group : Icons.person,
        color: isDark ? const Color(0xFF8C8C8C) : Colors.white,
        size: size * 0.62,
      ),
    );
  }
}
