import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style incoming friend requests ("新的朋友") page.
class FriendRequestsPage extends StatefulWidget {
  const FriendRequestsPage({
    super.key,
    this.title = '新的朋友',
    this.onHandled,
  });

  final String title;
  final VoidCallback? onHandled;

  @override
  State<FriendRequestsPage> createState() => _FriendRequestsPageState();
}

class _FriendRequestsPageState extends State<FriendRequestsPage> {
  final List<FriendApplicationInfo> _requests = [];
  bool _loading = true;
  String? _busyUserId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await OpenIM.iMManager.friendshipManager
          .getFriendApplicationListAsRecipient();
      if (!mounted) return;
      _requests
        ..clear()
        ..addAll(list);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _handle(FriendApplicationInfo req, bool accept) async {
    final uid = req.fromUserID;
    if (uid == null || uid.isEmpty || _busyUserId != null) return;

    setState(() => _busyUserId = uid);
    try {
      if (accept) {
        await OpenIM.iMManager.friendshipManager
            .acceptFriendApplication(userID: uid);
      } else {
        await OpenIM.iMManager.friendshipManager
            .refuseFriendApplication(userID: uid);
      }
      widget.onHandled?.call();
      await _load();
    } finally {
      if (mounted) setState(() => _busyUserId = null);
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
      body: _buildBody(theme),
    );
  }

  Widget _buildBody(ChatThemeData theme) {
    if (_loading && _requests.isEmpty) {
      return const SizedBox.shrink();
    }
    if (_requests.isEmpty) {
      return Center(
        child: Text(
          '暂无好友申请',
          style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
        ),
      );
    }

    return RefreshIndicator(
      color: theme.primaryColor,
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _requests.length,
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
          final req = _requests[index];
          final name = req.fromNickname?.trim().isNotEmpty == true
              ? req.fromNickname!
              : (req.fromUserID ?? '');
          final msg = req.reqMsg?.trim() ?? '';
          final result = req.handleResult ?? 0;
          final busy = _busyUserId == req.fromUserID;

          return Container(
            color: theme.surfaceColor,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                WeChatAvatar(
                  url: req.fromFaceURL,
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
                      if (msg.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          msg,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.secondaryTextColor,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (result == 0) ...[
                  TextButton(
                    onPressed: busy ? null : () => _handle(req, false),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.secondaryTextColor,
                      minimumSize: const Size(48, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: const Text('拒绝', style: TextStyle(fontSize: 13)),
                  ),
                  const SizedBox(width: 4),
                  ElevatedButton(
                    onPressed: busy ? null : () => _handle(req, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.primaryColor,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size(52, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    child: const Text('接受', style: TextStyle(fontSize: 13)),
                  ),
                ] else
                  Text(
                    result == 1 ? '已添加' : '已拒绝',
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
