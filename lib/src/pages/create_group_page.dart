import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/contacts_controller.dart';
import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style page to select friends and create a new group chat.
class CreateGroupPage extends StatefulWidget {
  const CreateGroupPage({
    super.key,
    required this.friends,
    this.title = '发起群聊',
    this.onCreated,
  });

  final List<FriendInfo> friends;
  final String title;
  final ValueChanged<GroupInfo>? onCreated;

  @override
  State<CreateGroupPage> createState() => _CreateGroupPageState();
}

class _CreateGroupPageState extends State<CreateGroupPage> {
  final TextEditingController _nameCtrl = TextEditingController();
  final Set<String> _selectedIds = {};
  bool _creating = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _toggle(String userID) {
    setState(() {
      if (!_selectedIds.add(userID)) {
        _selectedIds.remove(userID);
      }
    });
  }

  Future<void> _submit() async {
    if (_creating || _selectedIds.isEmpty) return;
    setState(() => _creating = true);

    try {
      final rawName = _nameCtrl.text.trim();
      final groupName = rawName.isNotEmpty
          ? rawName
          : widget.friends
              .where((f) => _selectedIds.contains(f.userID ?? f.friendUserID))
              .take(3)
              .map(ContactsController.displayNameOf)
              .join('、');

      final group = await OpenIM.iMManager.groupManager.createGroup(
        groupInfo: GroupInfo(
          groupID: '',
          groupName: groupName,
          groupType: 2,
        ),
        memberUserIDs: _selectedIds.toList(),
      );
      if (!mounted) return;
      widget.onCreated?.call(group);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('创建失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final canSubmit = _selectedIds.isNotEmpty && !_creating;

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
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: SizedBox(
                height: 32,
                child: ElevatedButton(
                  onPressed: canSubmit ? _submit : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.primaryColor,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor:
                        theme.primaryColor.withValues(alpha: 0.35),
                    disabledForegroundColor: Colors.white70,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  child: Text(
                    _selectedIds.isEmpty
                        ? '完成'
                        : '完成(${_selectedIds.length})',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
            ),
          ),
        ],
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
          Container(
            color: theme.surfaceColor,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: TextField(
              controller: _nameCtrl,
              style: TextStyle(color: theme.primaryTextColor, fontSize: 15),
              decoration: InputDecoration(
                hintText: '群聊名称（可选）',
                hintStyle: TextStyle(color: theme.hintTextColor, fontSize: 15),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.separated(
              itemCount: widget.friends.length,
              separatorBuilder: (_, __) => ColoredBox(
                color: theme.surfaceColor,
                child: Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 98,
                  color: theme.dividerColor,
                ),
              ),
              itemBuilder: (context, index) {
                final friend = widget.friends[index];
                final id = friend.userID ?? friend.friendUserID ?? '';
                final name = ContactsController.displayNameOf(friend);
                final selected = _selectedIds.contains(id);

                return Material(
                  color: theme.surfaceColor,
                  child: InkWell(
                    onTap: id.isEmpty ? null : () => _toggle(id),
                    child: SizedBox(
                      height: 56,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Icon(
                              selected
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: selected
                                  ? theme.primaryColor
                                  : theme.hintTextColor,
                              size: 22,
                            ),
                            const SizedBox(width: 12),
                            WeChatAvatar(
                              url: friend.faceURL,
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
                          ],
                        ),
                      ),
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
