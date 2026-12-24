# openim-chat-uikit

[English](README.md) | [简体中文](README.zh-CN.md)

WeChat-style Flutter UIKit for [OpenIM](https://www.openim.io), backed by [`flutter_openim_sdk_rust`](https://github.com/WooW-bot/openim-sdk-flutter-rust). Pure `ChangeNotifier` / `ValueNotifier` state management — zero GetX, Riverpod, or Bloc.

## Features

- **Conversations**: pinned/time sorting, unread badges (`99+` / muted dot), swipe actions (pin/read/delete), live search.
- **Chat**: WeChat bubbles with tails, group sender names, `@` mention picker (`@所有人` + members), quote reply, emoji panel, hold-to-talk voice bar (slide up to cancel), 4-column `+` tray (`照片` / `拍摄` / `位置` / `文件`), centered system tips, time separators, retry/revoke/copy/delete.
- **Media**: batch multi-image sending with auto scroll-to-bottom, disk caching (`extended_image`), iOS sandbox UUID path relocation, swipeable multi-image gallery with pinch-zoom, drag-down dismiss, and `Hero` transitions; cards for file, voice, video, location (JSON `{name, addr}`), contact card, and merged forward (`MergedMessagesPage`).
- **Contacts**: `新的朋友` (accept/refuse), `群聊` / `发起群聊`, `添加朋友`, instant local search, pinyin `A–Z` grouping + index bar, friend profile (remark/message/delete), live `OnFriendshipListener` sync.
- **Me & Settings**: `MePage` (light/dark/system theme switch, logout), `ChatSettingsPage` (mute, pin, clear history).
- **Theme**: `ChatThemeData.light` / `ChatThemeData.dark` via `ThemeExtension`.

## Quick Start

```yaml
dependencies:
  flutter_openim_sdk_rust:
    path: ../openim-sdk-flutter-rust
  openim_chat_uikit:
    path: ../openim-chat-uikit
```

```dart
await ImagePathResolver.warmUp();
await OpenIM.iMManager.initSDK(
  platformID: IMPlatform.ios,
  apiAddr: 'http://127.0.0.1:10002',
  wsAddr: 'ws://127.0.0.1:10001',
  dataDir: dataDir,
  listener: OnConnectListener(),
);
await UIKitEventBridge.instance.install();
await OpenIM.iMManager.login(userID: userID, token: token);

final convCtrl = ConversationController(eventBridge: UIKitEventBridge.instance);
ConversationListPage(
  controller: convCtrl,
  onTapConversation: (info) {
    final chatCtrl = ChatController(
      conversationID: info.conversationID,
      userID: info.userID,
      groupID: info.groupID,
      eventBridge: UIKitEventBridge.instance,
    );
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ChatPage(controller: chatCtrl, title: info.showName ?? '')),
    ).then((_) => chatCtrl.dispose());
  },
);
```

## Layout

```text
lib/
├── openim_chat_uikit.dart          # Barrel export
└── src/
    ├── event_bridge.dart           # Broadcast stream bridge for SDK listeners
    ├── theme/chat_theme.dart       # WeChat light/dark ThemeExtension
    ├── controllers/                # Conversation, Chat, Contacts (ChangeNotifier)
    ├── pages/                      # ConversationList, Chat, Contacts, Me, Settings, Media...
    ├── widgets/                    # WeChatAvatar, UnreadBadge, MessageBubble, ChatInputBar
    └── utils/                      # MessageFormatter, ImagePathResolver
example/                            # Runnable 3-tab demo app
```

## Example

```bash
cd example
flutter pub get && flutter analyze
flutter run
```

Supports Android, iOS, macOS, Linux, and Windows via `openim_ffi`.
