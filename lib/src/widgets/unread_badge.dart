import 'package:flutter/material.dart';

import '../theme/chat_theme.dart';

/// WeChat-style `#FA5151` unread badge (pill with `99+` cap or muted dot).
class UnreadBadge extends StatelessWidget {
  const UnreadBadge({
    super.key,
    required this.count,
    this.isMuted = false,
  });

  final int count;
  final bool isMuted;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();

    final theme = ChatThemeData.of(context);

    if (isMuted) {
      return Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          color: theme.dangerColor,
          shape: BoxShape.circle,
        ),
      );
    }

    final text = count > 99 ? '99+' : '$count';
    return Container(
      height: 18,
      constraints: const BoxConstraints(minWidth: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: theme.dangerColor,
        borderRadius: BorderRadius.circular(9),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}
