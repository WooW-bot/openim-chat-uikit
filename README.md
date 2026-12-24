# openim_chat_uikit

WeChat-style Flutter UI kit for OpenIM, built on `flutter_openim_sdk_rust` with pure Flutter `ChangeNotifier` / `ValueNotifier` (zero GetX, Riverpod, or Bloc dependencies).

## Usage

```dart
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

MaterialApp(
  theme: ThemeData.light().copyWith(extensions: const [ChatThemeData.light]),
  darkTheme: ThemeData.dark().copyWith(extensions: const [ChatThemeData.dark]),
  home: ConversationListPage(controller: conversationController),
);
```

## Structure

- `lib/src/theme/` — `ChatThemeData` (WeChat light/dark design tokens)
- `lib/src/controllers/` — `ConversationController`, `ChatController`
- `lib/src/widgets/` — `WeChatAvatar`, `UnreadBadge`, `MessageBubble`, `ChatInputBar`
- `lib/src/pages/` — `ConversationListPage`, `ChatPage`
