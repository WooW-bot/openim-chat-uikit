import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// Full-screen WeChat-style contact picker for sending personal contact cards
/// (`MessageType.card`).
class CardPickerPage extends StatefulWidget {
  const CardPickerPage({
    super.key,
    this.recipientName,
  });

  /// Optional display name of the chat/recipient receiving the card, shown
  /// inside the confirmation dialog.
  final String? recipientName;

  static Future<FriendInfo?> pick(
    BuildContext context, {
    String? recipientName,
  }) {
    return Navigator.of(context).push<FriendInfo>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CardPickerPage(recipientName: recipientName),
      ),
    );
  }

  @override
  State<CardPickerPage> createState() => _CardPickerPageState();
}

class _CardPickerPageState extends State<CardPickerPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  final List<FriendInfo> _friends = <FriendInfo>[];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadFriends();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFriends() async {
    try {
      final list = await OpenIM.iMManager.friendshipManager.getFriendList();
      if (!mounted) return;
      list.sort(
        (a, b) => _displayName(a)
            .toLowerCase()
            .compareTo(_displayName(b).toLowerCase()),
      );
      setState(() {
        _friends
          ..clear()
          ..addAll(list);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  static String _displayName(FriendInfo f) {
    final remark = f.remark?.trim() ?? '';
    if (remark.isNotEmpty) return remark;
    final nick = f.nickname?.trim() ?? '';
    if (nick.isNotEmpty) return nick;
    return f.userID ?? '';
  }

  static String _cardNickname(FriendInfo f) {
    final nick = f.nickname?.trim() ?? '';
    if (nick.isNotEmpty) return nick;
    final remark = f.remark?.trim() ?? '';
    if (remark.isNotEmpty) return remark;
    return f.userID ?? '';
  }

  List<FriendInfo> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _friends;
    return _friends.where((f) {
      final remark = (f.remark ?? '').toLowerCase();
      final nick = (f.nickname ?? '').toLowerCase();
      final id = (f.userID ?? '').toLowerCase();
      return remark.contains(q) || nick.contains(q) || id.contains(q);
    }).toList();
  }

  Future<void> _confirmAndReturn(FriendInfo friend) async {
    final theme = ChatThemeData.of(context);
    final cardName = _cardNickname(friend);
    final recipient = widget.recipientName?.trim() ?? '';
    final header = recipient.isNotEmpty ? '发送名片给：$recipient' : '发送名片';

    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black45,
      builder: (dlgCtx) => Dialog(
        backgroundColor: theme.surfaceColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 40),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      header,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.primaryTextColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      color: theme.dividerColor,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        WeChatAvatar(
                          url: friend.faceURL,
                          name: cardName,
                          size: 40,
                          radius: 5,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                cardName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.primaryTextColor,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '个人名片',
                                style: TextStyle(
                                  color: theme.secondaryTextColor,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
              SizedBox(
                height: 50,
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => Navigator.pop(dlgCtx, false),
                        child: Center(
                          child: Text(
                            '取消',
                            style: TextStyle(
                              color: theme.primaryTextColor,
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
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
                    Expanded(
                      child: InkWell(
                        onTap: () => Navigator.pop(dlgCtx, true),
                        child: Center(
                          child: Text(
                            '发送',
                            style: TextStyle(
                              color: theme.primaryColor,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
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
      ),
    );
    if (confirmed == true && mounted) {
      Navigator.of(context).pop(friend);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final items = _filtered;
    final hasQuery = _query.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: theme.surfaceColor,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leadingWidth: 68,
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(
              color: theme.primaryTextColor,
              fontSize: 15,
            ),
          ),
        ),
        title: Text(
          '选择联系人',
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
      body: Column(
        children: [
          ColoredBox(
            color: theme.pageBackground,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(
                  color: theme.primaryTextColor,
                  fontSize: 14.5,
                ),
                decoration: InputDecoration(
                  hintText: '搜索',
                  hintStyle: TextStyle(
                    color: theme.hintTextColor,
                    fontSize: 14.5,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    size: 19,
                    color: theme.hintTextColor,
                  ),
                  suffixIcon: hasQuery
                      ? IconButton(
                          icon: Icon(
                            Icons.cancel,
                            size: 17,
                            color: theme.hintTextColor,
                          ),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: theme.surfaceColor,
                  contentPadding: const EdgeInsets.symmetric(vertical: 9),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.hintTextColor,
                      ),
                    ),
                  )
                : items.isEmpty
                    ? Center(
                        child: Text(
                          hasQuery ? '未找到匹配联系人' : '暂无好友可发送名片',
                          style: TextStyle(
                            color: theme.hintTextColor,
                            fontSize: 14,
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 0.5,
                          thickness: 0.5,
                          indent: 68,
                          color: theme.dividerColor,
                        ),
                        itemBuilder: (_, i) {
                          final f = items[i];
                          final name = _displayName(f);
                          return InkWell(
                            onTap: () => _confirmAndReturn(f),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  WeChatAvatar(
                                    url: f.faceURL,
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
                                        fontSize: 15.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
