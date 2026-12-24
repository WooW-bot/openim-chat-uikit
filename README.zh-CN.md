# openim-chat-uikit

[English](README.md) | [简体中文](README.zh-CN.md)

基于 [`flutter_openim_sdk_rust`](https://github.com/WooW-bot/openim-sdk-flutter-rust) 的微信风格 Flutter UIKit。纯 `ChangeNotifier` / `ValueNotifier` 状态管理，零 GetX / Riverpod / Bloc 依赖。

## 特性

- **会话列表**：置顶与时间排序、未读角标（`99+` / 免打扰红点）、左滑操作（置顶 / 已读 / 删除）、实时搜索。
- **聊天页**：微信气泡小尖角、群昵称、群聊 `@` 选择器（`@所有人` + 群成员）、引用回复、内置 Emoji 面板、语音按住说话（上滑取消）、四格 `+` 面板（照片 / 拍摄 / 位置 / 文件）、居中系统通知、时间分割条、失败重发 / 复制 / 撤回 / 删除。
- **富媒体**：多图批量发送并自动滚到底、`extended_image` 磁盘缓存、iOS 沙盒路径重定位、多图左右滑画廊（双指缩放 + 下拉关闭 + `Hero` 过渡）；文件 / 语音 / 视频 / 位置（JSON `{name, addr}`）/ 名片 / 合并转发（`MergedMessagesPage`）卡片。
- **通讯录**：新的朋友（接受 / 拒绝）、群聊与发起群聊、添加朋友、本地搜索、拼音 `A–Z` 分组与右侧索引条、好友资料卡（改备注 / 发消息 / 删除）、`OnFriendshipListener` 实时同步。
- **我 & 设置**：`MePage`（跟随系统 / 浅色 / 深色切换、退出登录）、`ChatSettingsPage`（免打扰、置顶、清空记录）。
- **主题**：`ChatThemeData.light` / `ChatThemeData.dark`（`ThemeExtension`）。

## 快速接入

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

## 目录结构

```text
lib/
├── openim_chat_uikit.dart          # 统一导出
└── src/
    ├── event_bridge.dart           # SDK 监听广播桥接
    ├── theme/chat_theme.dart       # 微信浅色/深色主题
    ├── controllers/                # Conversation / Chat / Contacts
    ├── pages/                      # 会话列表、聊天、通讯录、我、设置、富媒体页等
    ├── widgets/                    # 头像、未读角标、消息气泡、输入栏
    └── utils/                      # 消息格式化、iOS 路径重定位
example/                            # 可直接运行的三 Tab 示例工程
```

## 运行示例

```bash
cd example
flutter pub get && flutter analyze
flutter run
```

通过 `openim_ffi` 支持 Android、iOS、macOS、Linux、Windows 五端。
