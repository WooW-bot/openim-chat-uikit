import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style blacklist management page (`通讯录黑名单`).
class BlacklistPage extends StatefulWidget {
  const BlacklistPage({
    super.key,
    this.title = '通讯录黑名单',
    this.onChanged,
  });

  final String title;
  final VoidCallback? onChanged;

  @override
  State<BlacklistPage> createState() => _BlacklistPageState();
}

class _BlacklistPageState extends State<BlacklistPage> {
  final List<BlacklistInfo> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await OpenIM.iMManager.friendshipManager.getBlacklist();
      if (!mounted) return;
      _items
        ..clear()
        ..addAll(list);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmRemove(BlacklistInfo info) async {
    final uid = info.userID;
    if (uid == null || uid.isEmpty) return;
    final name = info.nickname?.trim().isNotEmpty == true ? info.nickname! : uid;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('移出黑名单'),
        content: Text('确定将「$name」移出黑名单吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              '移出',
              style: TextStyle(color: ChatThemeData.of(context).primaryColor),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await OpenIM.iMManager.friendshipManager.removeBlacklist(userID: uid);
    widget.onChanged?.call();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_loading) ...[
              const CupertinoActivityIndicator(radius: 7),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                widget.title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.primaryTextColor,
                  fontSize: 17,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: ColoredBox(
            color: theme.dividerColor,
            child: const SizedBox(height: 0.5, width: double.infinity),
          ),
        ),
      ),
      body: _loading && _items.isEmpty
          ? const SizedBox.shrink()
          : _items.isEmpty
              ? Center(
                  child: Text(
                    '黑名单为空',
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 14,
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: theme.primaryColor,
                  onRefresh: _load,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => ColoredBox(
                      color: theme.surfaceColor,
                      child: Divider(
                        height: 0.5,
                        thickness: 0.5,
                        indent: 68,
                        color: theme.dividerColor,
                      ),
                    ),
                    itemBuilder: (context, index) {
                      final info = _items[index];
                      final name = info.nickname?.trim().isNotEmpty == true
                          ? info.nickname!
                          : (info.userID ?? '');
                      return Container(
                        color: theme.surfaceColor,
                        height: 58,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            WeChatAvatar(
                              url: info.faceURL,
                              name: name,
                              size: 40,
                              radius: 5,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.primaryTextColor,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => _confirmRemove(info),
                              child: Text(
                                '移出',
                                style: TextStyle(
                                  color: theme.primaryColor,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
