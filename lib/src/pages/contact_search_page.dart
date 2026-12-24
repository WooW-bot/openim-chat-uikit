import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/contacts_controller.dart';
import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// Instant local search page over loaded friends.
class ContactSearchPage extends StatefulWidget {
  const ContactSearchPage({
    super.key,
    required this.friends,
    this.onTapFriend,
  });

  final List<FriendInfo> friends;
  final ValueChanged<FriendInfo>? onTapFriend;

  @override
  State<ContactSearchPage> createState() => _ContactSearchPageState();
}

class _ContactSearchPageState extends State<ContactSearchPage> {
  final TextEditingController _ctrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(() {
      final next = _ctrl.text.trim().toLowerCase();
      if (next != _query) setState(() => _query = next);
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final filtered = _query.isEmpty
        ? widget.friends
        : widget.friends.where((f) {
            final name = ContactsController.displayNameOf(f).toLowerCase();
            final nick = (f.nickname ?? '').toLowerCase();
            final uid = (f.userID ?? f.friendUserID ?? '').toLowerCase();
            return name.contains(_query) ||
                nick.contains(_query) ||
                uid.contains(_query);
          }).toList();

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageBackground,
        foregroundColor: theme.primaryTextColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: TextField(
            controller: _ctrl,
            autofocus: true,
            style: TextStyle(color: theme.primaryTextColor, fontSize: 15),
            decoration: InputDecoration(
              hintText: '搜索联系人',
              hintStyle: TextStyle(color: theme.hintTextColor, fontSize: 15),
              prefixIcon:
                  Icon(Icons.search, color: theme.hintTextColor, size: 20),
              filled: true,
              fillColor: theme.inputFillColor,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide.none,
              ),
            ),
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
      body: filtered.isEmpty
          ? Center(
              child: Text(
                '没有匹配的联系人',
                style: TextStyle(color: theme.secondaryTextColor, fontSize: 14),
              ),
            )
          : ListView.separated(
              itemCount: filtered.length,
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
                final friend = filtered[index];
                final name = ContactsController.displayNameOf(friend);
                return Material(
                  color: theme.surfaceColor,
                  child: InkWell(
                    onTap: () => widget.onTapFriend?.call(friend),
                    child: SizedBox(
                      height: 56,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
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
    );
  }
}
