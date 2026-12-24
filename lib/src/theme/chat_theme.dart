import 'package:flutter/material.dart';

/// WeChat-inspired color and dimension tokens for [openim_chat_uikit].
///
/// Attach via `ThemeData(extensions: const [ChatThemeData.light])` or pass
/// directly to widgets. Falls back to [light] when no extension is registered.
@immutable
class ChatThemeData extends ThemeExtension<ChatThemeData> {
  const ChatThemeData({
    required this.pageBackground,
    required this.surfaceColor,
    required this.dividerColor,
    required this.selfBubbleColor,
    required this.peerBubbleColor,
    required this.selfTextColor,
    required this.peerTextColor,
    required this.primaryColor,
    required this.dangerColor,
    required this.primaryTextColor,
    required this.secondaryTextColor,
    required this.hintTextColor,
    required this.inputBarBackground,
    required this.inputFillColor,
    this.avatarRadius = 6.0,
    this.bubbleRadius = 6.0,
  });

  final Color pageBackground;
  final Color surfaceColor;
  final Color dividerColor;
  final Color selfBubbleColor;
  final Color peerBubbleColor;
  final Color selfTextColor;
  final Color peerTextColor;
  final Color primaryColor;
  final Color dangerColor;
  final Color primaryTextColor;
  final Color secondaryTextColor;
  final Color hintTextColor;
  final Color inputBarBackground;
  final Color inputFillColor;
  final double avatarRadius;
  final double bubbleRadius;

  static const light = ChatThemeData(
    pageBackground: Color(0xFFEDEDED),
    surfaceColor: Color(0xFFFFFFFF),
    dividerColor: Color(0xFFE5E5E5),
    selfBubbleColor: Color(0xFF95EC69),
    peerBubbleColor: Color(0xFFFFFFFF),
    selfTextColor: Color(0xFF181818),
    peerTextColor: Color(0xFF181818),
    primaryColor: Color(0xFF07C160),
    dangerColor: Color(0xFFFA5151),
    primaryTextColor: Color(0xFF181818),
    secondaryTextColor: Color(0xFF888888),
    hintTextColor: Color(0xFFB2B2B2),
    inputBarBackground: Color(0xFFF7F7F7),
    inputFillColor: Color(0xFFFFFFFF),
  );

  static const dark = ChatThemeData(
    pageBackground: Color(0xFF111111),
    surfaceColor: Color(0xFF191919),
    dividerColor: Color(0xFF2C2C2C),
    selfBubbleColor: Color(0xFF3EB575),
    peerBubbleColor: Color(0xFF2C2C2C),
    selfTextColor: Color(0xFF111111),
    peerTextColor: Color(0xFFE5E5E5),
    primaryColor: Color(0xFF07C160),
    dangerColor: Color(0xFFFA5151),
    primaryTextColor: Color(0xFFE5E5E5),
    secondaryTextColor: Color(0xFF888888),
    hintTextColor: Color(0xFF5C5C5C),
    inputBarBackground: Color(0xFF1E1E1E),
    inputFillColor: Color(0xFF2C2C2C),
  );

  static ChatThemeData of(BuildContext context) {
    final ext = Theme.of(context).extension<ChatThemeData>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  ChatThemeData copyWith({
    Color? pageBackground,
    Color? surfaceColor,
    Color? dividerColor,
    Color? selfBubbleColor,
    Color? peerBubbleColor,
    Color? selfTextColor,
    Color? peerTextColor,
    Color? primaryColor,
    Color? dangerColor,
    Color? primaryTextColor,
    Color? secondaryTextColor,
    Color? hintTextColor,
    Color? inputBarBackground,
    Color? inputFillColor,
    double? avatarRadius,
    double? bubbleRadius,
  }) {
    return ChatThemeData(
      pageBackground: pageBackground ?? this.pageBackground,
      surfaceColor: surfaceColor ?? this.surfaceColor,
      dividerColor: dividerColor ?? this.dividerColor,
      selfBubbleColor: selfBubbleColor ?? this.selfBubbleColor,
      peerBubbleColor: peerBubbleColor ?? this.peerBubbleColor,
      selfTextColor: selfTextColor ?? this.selfTextColor,
      peerTextColor: peerTextColor ?? this.peerTextColor,
      primaryColor: primaryColor ?? this.primaryColor,
      dangerColor: dangerColor ?? this.dangerColor,
      primaryTextColor: primaryTextColor ?? this.primaryTextColor,
      secondaryTextColor: secondaryTextColor ?? this.secondaryTextColor,
      hintTextColor: hintTextColor ?? this.hintTextColor,
      inputBarBackground: inputBarBackground ?? this.inputBarBackground,
      inputFillColor: inputFillColor ?? this.inputFillColor,
      avatarRadius: avatarRadius ?? this.avatarRadius,
      bubbleRadius: bubbleRadius ?? this.bubbleRadius,
    );
  }

  @override
  ChatThemeData lerp(ThemeExtension<ChatThemeData>? other, double t) {
    if (other is! ChatThemeData) return this;
    return ChatThemeData(
      pageBackground: Color.lerp(pageBackground, other.pageBackground, t)!,
      surfaceColor: Color.lerp(surfaceColor, other.surfaceColor, t)!,
      dividerColor: Color.lerp(dividerColor, other.dividerColor, t)!,
      selfBubbleColor: Color.lerp(selfBubbleColor, other.selfBubbleColor, t)!,
      peerBubbleColor: Color.lerp(peerBubbleColor, other.peerBubbleColor, t)!,
      selfTextColor: Color.lerp(selfTextColor, other.selfTextColor, t)!,
      peerTextColor: Color.lerp(peerTextColor, other.peerTextColor, t)!,
      primaryColor: Color.lerp(primaryColor, other.primaryColor, t)!,
      dangerColor: Color.lerp(dangerColor, other.dangerColor, t)!,
      primaryTextColor:
          Color.lerp(primaryTextColor, other.primaryTextColor, t)!,
      secondaryTextColor:
          Color.lerp(secondaryTextColor, other.secondaryTextColor, t)!,
      hintTextColor: Color.lerp(hintTextColor, other.hintTextColor, t)!,
      inputBarBackground:
          Color.lerp(inputBarBackground, other.inputBarBackground, t)!,
      inputFillColor: Color.lerp(inputFillColor, other.inputFillColor, t)!,
      avatarRadius: avatarRadius + (other.avatarRadius - avatarRadius) * t,
      bubbleRadius: bubbleRadius + (other.bubbleRadius - bubbleRadius) * t,
    );
  }
}
