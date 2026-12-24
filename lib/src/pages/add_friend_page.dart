import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style page to search a user by ID and send a friend request.
class AddFriendPage extends StatefulWidget {
  const AddFriendPage({
    super.key,
    this.title = '添加朋友',
  });

  final String title;

  @override
  State<AddFriendPage> createState() => _AddFriendPageState();
}

class _AddFriendPageState extends State<AddFriendPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _reasonCtrl = TextEditingController();

  PublicUserInfo? _result;
  bool _searching = false;
  bool _sending = false;
  String? _status;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final uid = _searchCtrl.text.trim();
    if (uid.isEmpty || _searching) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _result = null;
      _status = null;
    });

    try {
      final list = await OpenIM.iMManager.userManager
          .getUsersInfo(userIDList: [uid]);
      if (!mounted) return;
      if (list.isEmpty) {
        setState(() => _status = '未找到该用户');
      } else {
        setState(() => _result = list.first);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = '查询失败：$e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _sendRequest(String userID) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _status = null;
    });

    try {
      await OpenIM.iMManager.friendshipManager.addFriend(
        userID: userID,
        reason: _reasonCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() => _status = '已发送好友申请');
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = '发送失败：$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final user = _result;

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
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  style: TextStyle(color: theme.primaryTextColor, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: '输入 User ID',
                    hintStyle:
                        TextStyle(color: theme.hintTextColor, fontSize: 15),
                    prefixIcon:
                        Icon(Icons.search, color: theme.hintTextColor, size: 20),
                    filled: true,
                    fillColor: theme.inputFillColor,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 40,
                child: ElevatedButton(
                  onPressed: _searching ? null : _search,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.primaryColor,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  child: const Text('搜索'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_searching) const Center(child: CircularProgressIndicator()),
          if (user != null) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.surfaceColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      WeChatAvatar(
                        url: user.faceURL,
                        name: user.nickname ?? user.userID,
                        size: 52,
                        radius: 6,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.nickname?.trim().isNotEmpty == true
                                  ? user.nickname!
                                  : (user.userID ?? ''),
                              style: TextStyle(
                                color: theme.primaryTextColor,
                                fontSize: 17,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'ID: ${user.userID ?? ''}',
                              style: TextStyle(
                                color: theme.secondaryTextColor,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _reasonCtrl,
                    style:
                        TextStyle(color: theme.primaryTextColor, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: '验证消息（可选）',
                      hintStyle:
                          TextStyle(color: theme.hintTextColor, fontSize: 14),
                      filled: true,
                      fillColor: theme.pageBackground,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 42,
                    child: ElevatedButton(
                      onPressed: _sending || (user.userID?.isEmpty ?? true)
                          ? null
                          : () => _sendRequest(user.userID!),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.primaryColor,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      child: const Text('添加到通讯录'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_status != null) ...[
            const SizedBox(height: 14),
            Center(
              child: Text(
                _status!,
                style: TextStyle(
                  color: theme.secondaryTextColor,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
