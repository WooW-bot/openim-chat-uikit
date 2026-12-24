import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';

import '../controllers/contacts_controller.dart';
import '../theme/chat_theme.dart';
import '../widgets/wechat_avatar.dart';

/// WeChat-style contacts page powered by [ContactsController].
class ContactsPage extends StatefulWidget {
  const ContactsPage({
    super.key,
    required this.controller,
    this.title = '通讯录',
    this.onTapFriend,
    this.emptyBuilder,
  });

  final ContactsController controller;
  final String title;
  final ValueChanged<FriendInfo>? onTapFriend;
  final WidgetBuilder? emptyBuilder;

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  @override
  void initState() {
    super.initState();
    widget.controller.load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);

    return Scaffold(
      backgroundColor: theme.surfaceColor,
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
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final items = widget.controller.friends;
          if (widget.controller.isLoading && items.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (items.isEmpty) {
            return widget.emptyBuilder?.call(context) ??
                Center(
                  child: Text(
                    '暂无联系人',
                    style: TextStyle(
                      color: theme.secondaryTextColor,
                      fontSize: 14,
                    ),
                  ),
                );
          }

          return RefreshIndicator(
            color: theme.primaryColor,
            onRefresh: widget.controller.load,
            child: ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => Divider(
                height: 0.5,
                thickness: 0.5,
                indent: 68,
                color: theme.dividerColor,
              ),
              itemBuilder: (context, index) {
                final friend = items[index];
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
        },
      ),
    );
  }
}
