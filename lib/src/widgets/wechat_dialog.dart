import 'package:flutter/material.dart';

import '../theme/chat_theme.dart';

/// Displays a WeChat-style centered confirmation dialog (`12px` radius,
/// centered copy, `0.5px` horizontal & vertical dividers, 50/50 buttons).
///
/// Returns `true` when the user confirms, `false` when cancelled, or `null`
/// when dismissed via barrier/back.
Future<bool?> showWeChatConfirmDialog(
  BuildContext context, {
  required String title,
  String? content,
  String cancelLabel = '取消',
  String confirmLabel = '确定',
  bool isDestructive = false,
  bool showCancel = true,
}) {
  final theme = ChatThemeData.of(context);
  return showDialog<bool>(
    context: context,
    barrierColor: Colors.black45,
    builder: (dlgCtx) => Dialog(
      backgroundColor: theme.surfaceColor,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: theme.primaryTextColor,
                  ),
                ),
                if (content != null && content.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    content,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.45,
                      color: theme.secondaryTextColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
          SizedBox(
            height: 52,
            child: Row(
              children: [
                if (showCancel) ...[
                  Expanded(
                    child: InkWell(
                      onTap: () => Navigator.of(dlgCtx).pop(false),
                      child: Center(
                        child: Text(
                          cancelLabel,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: theme.primaryTextColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                  VerticalDivider(
                    width: 0.5,
                    thickness: 0.5,
                    color: theme.dividerColor,
                  ),
                ],
                Expanded(
                  child: InkWell(
                    onTap: () => Navigator.of(dlgCtx).pop(true),
                    child: Center(
                      child: Text(
                        confirmLabel,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: isDestructive
                              ? theme.dangerColor
                              : theme.primaryColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
