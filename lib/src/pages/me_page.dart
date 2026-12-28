import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style personal profile ("我") page.
class MePage extends StatelessWidget {
  const MePage({
    super.key,
    required this.userInfo,
    this.themeMode = ThemeMode.system,
    this.languageLabel,
    this.onThemeModeChanged,
    this.onTapProfile,
    this.onTapBlacklist,
    this.onTapLanguage,
    this.onTapAbout,
    this.onLogout,
  });

  final UserInfo? userInfo;
  final ThemeMode themeMode;
  final String? languageLabel;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final VoidCallback? onTapProfile;
  final VoidCallback? onTapBlacklist;
  final VoidCallback? onTapLanguage;
  final VoidCallback? onTapAbout;
  final Future<void> Function()? onLogout;

  String get _displayName {
    final nick = userInfo?.nickname?.trim() ?? '';
    if (nick.isNotEmpty) return nick;
    return userInfo?.userID ?? OpenIM.iMManager.userID;
  }

  String get _userID => userInfo?.userID ?? OpenIM.iMManager.userID;

  static String _themeLabel(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => '浅色',
      ThemeMode.dark => '深色',
      ThemeMode.system => '跟随系统',
    };
  }

  void _pickThemeMode(BuildContext context) {
    final cb = onThemeModeChanged;
    if (cb == null) return;

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final mode in const [
                ThemeMode.system,
                ThemeMode.light,
                ThemeMode.dark,
              ])
                ListTile(
                  title: Text(_themeLabel(mode)),
                  trailing: mode == themeMode
                      ? Icon(
                          Icons.check_rounded,
                          color: ChatThemeData.of(context).primaryColor,
                        )
                      : null,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    cb(mode);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final cb = onLogout;
    if (cb == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('确定要退出当前账号吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              '退出',
              style: TextStyle(color: ChatThemeData.of(context).dangerColor),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await cb();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);

    return Scaffold(
      backgroundColor: theme.pageBackground,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Material(
            color: theme.surfaceColor,
            child: InkWell(
              onTap: onTapProfile,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  MediaQuery.paddingOf(context).top + 28,
                  20,
                  28,
                ),
                child: Row(
                  children: [
                    WeChatAvatar(
                      url: userInfo?.faceURL,
                      name: _displayName,
                      size: 64,
                      radius: 6,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.primaryTextColor,
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              if (_userID.isEmpty) return;
                              Clipboard.setData(ClipboardData(text: _userID));
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  const SnackBar(
                                    content: Text('已复制ID'),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                            },
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    'ID: $_userID',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: theme.secondaryTextColor,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.copy_rounded,
                                  size: 13,
                                  color: theme.secondaryTextColor,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onTapProfile != null)
                      Icon(
                        Icons.chevron_right_rounded,
                        color: theme.hintTextColor,
                        size: 20,
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (onTapBlacklist != null) ...[
            _row(
              theme: theme,
              icon: Icons.block_outlined,
              label: '通讯录黑名单',
              onTap: onTapBlacklist!,
            ),
            if (onThemeModeChanged != null || onTapLanguage != null)
              ColoredBox(
                color: theme.surfaceColor,
                child: Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 50,
                  color: theme.dividerColor,
                ),
              )
            else
              const SizedBox(height: 8),
          ],
          if (onThemeModeChanged != null) ...[
            _row(
              theme: theme,
              icon: Icons.dark_mode_outlined,
              label: '外观',
              trailing: _themeLabel(themeMode),
              onTap: () => _pickThemeMode(context),
            ),
            if (onTapLanguage != null)
              ColoredBox(
                color: theme.surfaceColor,
                child: Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 50,
                  color: theme.dividerColor,
                ),
              )
            else
              const SizedBox(height: 8),
          ],
          if (onTapLanguage != null) ...[
            _row(
              theme: theme,
              icon: Icons.language_outlined,
              label: '语言设置',
              trailing: languageLabel,
              onTap: onTapLanguage!,
            ),
            const SizedBox(height: 8),
          ],
          if (onTapAbout != null) ...[
            _row(
              theme: theme,
              icon: Icons.info_outline_rounded,
              label: '关于我们',
              onTap: onTapAbout!,
            ),
            const SizedBox(height: 8),
          ],
          if (onLogout != null)
            Material(
              color: theme.surfaceColor,
              child: InkWell(
                onTap: () => _confirmLogout(context),
                child: SizedBox(
                  height: 54,
                  child: Center(
                    child: Text(
                      '退出登录',
                      style: TextStyle(
                        color: theme.dangerColor,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row({
    required ChatThemeData theme,
    required IconData icon,
    required String label,
    String? trailing,
    required VoidCallback onTap,
  }) {
    return Material(
      color: theme.surfaceColor,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 54,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(icon, color: theme.primaryTextColor, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: theme.primaryTextColor,
                      fontSize: 16,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  Text(
                    trailing,
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Icon(
                  Icons.chevron_right_rounded,
                  color: theme.hintTextColor,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
