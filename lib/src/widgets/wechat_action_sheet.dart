import 'package:flutter/material.dart';

import '../theme/chat_theme.dart';

/// One option inside [showWeChatActionSheet].
class WeChatActionSheetItem<T> {
  const WeChatActionSheetItem({
    required this.label,
    required this.value,
    this.isDestructive = false,
    this.isSelected = false,
  });

  final String label;
  final T value;
  final bool isDestructive;
  final bool isSelected;
}

/// WeChat-style bottom action sheet adapted to [ChatThemeData] (supports light
/// and dark mode): rounded top card, centered labels, 0.5px dividers, 8px
/// separator gap, and a centered cancel button.
Future<T?> showWeChatActionSheet<T>({
  required BuildContext context,
  required List<WeChatActionSheetItem<T>> items,
  String? title,
  String cancelText = '取消',
}) {
  final theme = ChatThemeData.of(context);
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: theme.surfaceColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (sheetCtx) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null && title.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: theme.secondaryTextColor,
                ),
              ),
            ),
            Divider(
              height: 0.5,
              thickness: 0.5,
              color: theme.dividerColor,
            ),
          ],
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Divider(
                height: 0.5,
                thickness: 0.5,
                color: theme.dividerColor,
              ),
            InkWell(
              onTap: () => Navigator.of(sheetCtx).pop(items[i].value),
              child: SizedBox(
                height: 56,
                width: double.infinity,
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        items[i].label,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: items[i].isSelected
                              ? FontWeight.w500
                              : FontWeight.w400,
                          color: items[i].isDestructive
                              ? theme.dangerColor
                              : items[i].isSelected
                                  ? theme.primaryColor
                                  : theme.primaryTextColor,
                        ),
                      ),
                      if (items[i].isSelected) ...[
                        const SizedBox(width: 6),
                        Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: theme.primaryColor,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
          Container(height: 8, color: theme.pageBackground),
          InkWell(
            onTap: () => Navigator.of(sheetCtx).pop(),
            child: SizedBox(
              height: 56,
              width: double.infinity,
              child: Center(
                child: Text(
                  cancelText,
                  style: TextStyle(
                    fontSize: 17,
                    color: theme.primaryTextColor,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
