import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

/// 解析当前运行平台对应的 OpenIM `platformID`。
int resolveIMPlatformID() {
  if (Platform.isIOS) return IMPlatform.ios;
  if (Platform.isAndroid) return IMPlatform.android;
  if (Platform.isMacOS) return IMPlatform.xos;
  if (Platform.isWindows) return IMPlatform.windows;
  if (Platform.isLinux) return IMPlatform.linux;
  return IMPlatform.web;
}

/// 统一初始化 OpenIM SDK、挂载事件桥接并完成登录。
Future<void> initAndLoginIM({
  required String userID,
  required String imToken,
  required String apiAddr,
  required String wsAddr,
  required String dataDir,
  int platformID = 0,
  VoidCallback? onSessionInvalidated,
}) async {
  final resolvedPlatformID = platformID > 0 ? platformID : resolveIMPlatformID();
  await OpenIM.iMManager.initSDK(
    platformID: resolvedPlatformID,
    apiAddr: apiAddr,
    wsAddr: wsAddr,
    dataDir: dataDir,
    listener: OnConnectListener(
      onConnectSuccess: () => UIKitEventBridge.instance.notifyReconnected(),
      onUserTokenExpired: onSessionInvalidated,
      onKickedOffline: onSessionInvalidated,
    ),
  );
  await UIKitEventBridge.instance.install();
  await OpenIM.iMManager.login(
    userID: userID,
    token: imToken,
    checkLoginStatus: false,
  );
}
