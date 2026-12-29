import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Renders a WeChat-style vector icon bundled under `openim_chat_uikit/assets/icons/`.
class WeChatIcon extends StatelessWidget {
  const WeChatIcon(
    this.name, {
    super.key,
    this.size = 24,
    this.color,
  });

  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? IconTheme.of(context).color ?? Colors.black87;
    return SvgPicture.asset(
      'assets/icons/$name.svg',
      package: 'openim_chat_uikit',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
    );
  }
}
