import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style self profile editing page (`个人信息`).
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({
    super.key,
    required this.userInfo,
    this.title = '个人信息',
    this.onSaved,
  });

  final UserInfo? userInfo;
  final String title;
  final VoidCallback? onSaved;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late String _nickname;
  late String _faceUrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nickname = widget.userInfo?.nickname?.trim() ?? '';
    _faceUrl = widget.userInfo?.faceURL?.trim() ?? '';
  }

  String get _userID => widget.userInfo?.userID ?? OpenIM.iMManager.userID;

  Future<void> _editField({
    required String title,
    required String hint,
    required String initialValue,
    required Future<void> Function(String value) onSubmit,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, ctrl.text.trim()),
            child: Text(
              '保存',
              style: TextStyle(color: ChatThemeData.of(context).primaryColor),
            ),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result == null || _saving) return;

    setState(() => _saving = true);
    try {
      await onSubmit(result);
      final updated = await OpenIM.iMManager.userManager.getSelfUserInfo();
      OpenIM.iMManager.userInfo = updated;
      widget.onSaved?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final display = _nickname.isNotEmpty ? _nickname : _userID;

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          widget.title,
          style: TextStyle(
            color: theme.primaryTextColor,
            fontSize: 17,
            fontWeight: FontWeight.w500,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: ColoredBox(
            color: theme.dividerColor,
            child: const SizedBox(height: 0.5, width: double.infinity),
          ),
        ),
      ),
      body: ListView(
        children: [
          Material(
            color: theme.surfaceColor,
            child: InkWell(
              onTap: () => _editField(
                title: '设置头像 URL',
                hint: '输入头像图片地址',
                initialValue: _faceUrl,
                onSubmit: (val) async {
                  await OpenIM.iMManager.userManager.setSelfInfo(faceURL: val);
                  if (mounted) setState(() => _faceUrl = val);
                },
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '头像',
                        style: TextStyle(
                          color: theme.primaryTextColor,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    WeChatAvatar(
                      url: _faceUrl,
                      name: display,
                      size: 52,
                      radius: 6,
                    ),
                    const SizedBox(width: 6),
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
          ColoredBox(
            color: theme.surfaceColor,
            child: Divider(
              height: 0.5,
              thickness: 0.5,
              indent: 16,
              color: theme.dividerColor,
            ),
          ),
          _infoRow(
            theme: theme,
            label: '名字',
            value: display,
            onTap: () => _editField(
              title: '修改名字',
              hint: '输入昵称',
              initialValue: _nickname,
              onSubmit: (val) async {
                if (val.isEmpty) return;
                await OpenIM.iMManager.userManager.setSelfInfo(nickname: val);
                if (mounted) setState(() => _nickname = val);
              },
            ),
          ),
          ColoredBox(
            color: theme.surfaceColor,
            child: Divider(
              height: 0.5,
              thickness: 0.5,
              indent: 16,
              color: theme.dividerColor,
            ),
          ),
          _infoRow(
            theme: theme,
            label: 'ID',
            value: _userID,
          ),
        ],
      ),
    );
  }

  Widget _infoRow({
    required ChatThemeData theme,
    required String label,
    required String value,
    VoidCallback? onTap,
  }) {
    final row = SizedBox(
      height: 54,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(color: theme.primaryTextColor, fontSize: 16),
              ),
            ),
            Text(
              value,
              style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.hintTextColor,
                size: 20,
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return ColoredBox(color: theme.surfaceColor, child: row);
    return Material(
      color: theme.surfaceColor,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}
