import 'package:flutter/material.dart';

import '../theme/chat_theme.dart';

/// Preset mute durations matching mainstream IM conventions (OpenIM / QQ).
const List<({String label, int seconds})> kGroupMutePresets = [
  (label: '10 分钟', seconds: 600),
  (label: '1 小时', seconds: 3600),
  (label: '12 小时', seconds: 43200),
  (label: '1 天', seconds: 86400),
];

/// Formats [muteEndTimeMs] into a concise badge label when actively muted.
String? formatMuteUntilLabel(int? muteEndTimeMs) {
  if (muteEndTimeMs == null || muteEndTimeMs <= 0) return null;
  final now = DateTime.now();
  if (muteEndTimeMs <= now.millisecondsSinceEpoch) return null;
  final end = DateTime.fromMillisecondsSinceEpoch(muteEndTimeMs);
  final hh = end.hour.toString().padLeft(2, '0');
  final mm = end.minute.toString().padLeft(2, '0');
  final sameDay =
      end.year == now.year && end.month == now.month && end.day == now.day;
  if (sameDay) return '已禁言 · 至 $hh:$mm';
  return '已禁言 · 至 ${end.month}月${end.day}日 $hh:$mm';
}

/// Shows a bottom sheet to pick a group member mute duration (in seconds).
///
/// Returns `0` to unmute, a positive duration in seconds to mute, or `null` if
/// cancelled.
Future<int?> showGroupMuteDurationSheet(
  BuildContext context, {
  required String displayName,
  required bool isMuted,
}) {
  final theme = ChatThemeData.of(context);
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: theme.surfaceColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              '设置「$displayName」禁言时长',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.secondaryTextColor,
                fontSize: 13,
              ),
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
          for (final preset in kGroupMutePresets)
            ListTile(
              title: Text(
                preset.label,
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.primaryTextColor, fontSize: 16),
              ),
              onTap: () => Navigator.pop(sheetCtx, preset.seconds),
            ),
          if (isMuted) ...[
            Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
            ListTile(
              title: Text(
                '解除禁言',
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.primaryColor, fontSize: 16),
              ),
              onTap: () => Navigator.pop(sheetCtx, 0),
            ),
          ],
          Container(height: 6, color: theme.pageBackground),
          ListTile(
            title: Text(
              '取消',
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.secondaryTextColor, fontSize: 16),
            ),
            onTap: () => Navigator.pop(sheetCtx),
          ),
        ],
      ),
    ),
  );
}
