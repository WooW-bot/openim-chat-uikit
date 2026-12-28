import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// Group join applications page for owners/admins (`getGroupApplicationListAsRecipient`).
class GroupRequestsPage extends StatefulWidget {
  const GroupRequestsPage({
    super.key,
    this.title = '入群申请',
    this.groupID,
    this.onChanged,
  });

  final String title;
  /// When provided, filters applications to this group.
  final String? groupID;
  final VoidCallback? onChanged;

  @override
  State<GroupRequestsPage> createState() => _GroupRequestsPageState();
}

class _GroupRequestsPageState extends State<GroupRequestsPage> {
  final List<GroupApplicationInfo> _items = [];
  bool _loading = true;
  final Set<String> _handling = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list =
          await OpenIM.iMManager.groupManager.getGroupApplicationListAsRecipient();
      if (!mounted) return;
      final gid = widget.groupID;
      _items
        ..clear()
        ..addAll(
          gid != null && gid.isNotEmpty
              ? list.where((e) => e.groupID == gid)
              : list,
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _keyOf(GroupApplicationInfo item) =>
      '${item.groupID ?? ''}_${item.userID ?? ''}';

  Future<void> _handle(GroupApplicationInfo item, {required bool accept}) async {
    final gid = item.groupID ?? '';
    final uid = item.userID ?? '';
    if (gid.isEmpty || uid.isEmpty) return;
    final key = _keyOf(item);
    if (_handling.contains(key)) return;

    setState(() => _handling.add(key));
    try {
      if (accept) {
        await OpenIM.iMManager.groupManager.acceptGroupApplication(
          groupID: gid,
          userID: uid,
        );
      } else {
        await OpenIM.iMManager.groupManager.refuseGroupApplication(
          groupID: gid,
          userID: uid,
        );
      }
      widget.onChanged?.call();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('操作失败: $e')),
      );
    } finally {
      if (mounted) setState(() => _handling.remove(key));
    }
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
            Text(
              widget.title,
              style: TextStyle(
                color: theme.primaryTextColor,
                fontSize: 17,
                fontWeight: FontWeight.w500,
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
      body: _items.isEmpty && !_loading
          ? Center(
              child: Text(
                '暂无入群申请',
                style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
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
                  final item = _items[index];
                  final name = item.nickname?.trim().isNotEmpty == true
                      ? item.nickname!
                      : (item.userID ?? '');
                  final groupName = item.groupName?.trim().isNotEmpty == true
                      ? item.groupName!
                      : (item.groupID ?? '');
                  final reqMsg = item.reqMsg?.trim() ?? '';
                  final handleResult = item.handleResult ?? 0; // 0: pending, 1: accepted, -1: refused
                  final busy = _handling.contains(_keyOf(item));

                  return Container(
                    color: theme.surfaceColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        WeChatAvatar(
                          url: item.userFaceURL,
                          name: name,
                          size: 42,
                          radius: 5,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.primaryTextColor,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '申请加入：$groupName${reqMsg.isNotEmpty ? '（$reqMsg）' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.secondaryTextColor,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (handleResult == 1)
                          Text(
                            '已同意',
                            style: TextStyle(
                              color: theme.secondaryTextColor,
                              fontSize: 13,
                            ),
                          )
                        else if (handleResult == -1)
                          Text(
                            '已拒绝',
                            style: TextStyle(
                              color: theme.secondaryTextColor,
                              fontSize: 13,
                            ),
                          )
                        else if (busy)
                          const CupertinoActivityIndicator(radius: 8)
                        else
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () => _handle(item, accept: false),
                                child: Text(
                                  '拒绝',
                                  style: TextStyle(color: theme.dangerColor),
                                ),
                              ),
                              ElevatedButton(
                                onPressed: () => _handle(item, accept: true),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.primaryColor,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                ),
                                child: const Text('同意'),
                              ),
                            ],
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
