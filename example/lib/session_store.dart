import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SessionData {
  const SessionData({
    required this.userID,
    required this.imToken,
    required this.chatToken,
    required this.chatApiAddr,
    required this.apiAddr,
    required this.wsAddr,
    required this.dataDir,
    required this.platformID,
  });

  final String userID;
  final String imToken;
  final String chatToken;
  final String chatApiAddr;
  final String apiAddr;
  final String wsAddr;
  final String dataDir;
  final int platformID;
}

/// 分层持久化登录态存储：
/// - 敏感凭证（`userID` + `imToken` + `chatToken` 原子 JSON）：`FlutterSecureStorage`
/// - 非敏感配置（`userID`、服务器地址、`dataDir`、`platformID`）：`SharedPreferences`
/// - IM SDK SQLite 数据目录：`path_provider` 的 `getApplicationDocumentsDirectory()/openim`
class SessionStore {
  SessionStore._();

  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: true,
      resetOnError: true,
    ),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );

  // Secure storage key（原子保存 userID + imToken + chatToken，避免跨存储错配）
  static const _kCredentials = 'openim.session.credentials';

  // SharedPreferences keys
  static const _kUserID = 'openim.session.userID';
  static const _kChatApiAddr = 'openim.session.chatApiAddr';
  static const _kApiAddr = 'openim.session.apiAddr';
  static const _kWsAddr = 'openim.session.wsAddr';
  static const _kDataDir = 'openim.session.dataDir';
  static const _kPlatformID = 'openim.session.platformID';

  /// 返回持久化的 IM SDK 本地数据库目录（`Documents/openim`）。
  static Future<String> defaultDataDir() async {
    final docDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${docDir.path}/openim');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  static Future<String> _ensureDataDir(String storedDataDir) async {
    if (storedDataDir.isNotEmpty) {
      try {
        final dir = Directory(storedDataDir);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        return dir.path;
      } catch (e) {
        debugPrint(
          '[SessionStore] stored dataDir unavailable ($storedDataDir): $e, falling back to defaultDataDir',
        );
      }
    }
    return defaultDataDir();
  }

  static Future<SessionData?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userID = prefs.getString(_kUserID) ?? '';
      final apiAddr = prefs.getString(_kApiAddr) ?? '';
      final wsAddr = prefs.getString(_kWsAddr) ?? '';
      if (userID.isEmpty || apiAddr.isEmpty || wsAddr.isEmpty) {
        return null;
      }

      final rawCreds = await _secureStorage.read(key: _kCredentials);
      if (rawCreds == null || rawCreds.isEmpty) {
        debugPrint(
          '[SessionStore] userID found but credentials missing in secure storage',
        );
        return null;
      }
      final decoded = jsonDecode(rawCreds);
      if (decoded is! Map<String, dynamic>) {
        debugPrint('[SessionStore] invalid credentials payload, clearing');
        await clear();
        return null;
      }
      final credUserID = (decoded['userID'] ?? '').toString();
      final imToken = (decoded['imToken'] ?? '').toString();
      final chatToken = (decoded['chatToken'] ?? '').toString();
      if (imToken.isEmpty || credUserID != userID) {
        debugPrint(
          '[SessionStore] credentials mismatch (prefs=$userID creds=$credUserID), ignoring',
        );
        return null;
      }

      final storedDataDir = prefs.getString(_kDataDir) ?? '';
      final dataDir = await _ensureDataDir(storedDataDir);

      return SessionData(
        userID: userID,
        imToken: imToken,
        chatToken: chatToken,
        chatApiAddr: prefs.getString(_kChatApiAddr) ?? '',
        apiAddr: apiAddr,
        wsAddr: wsAddr,
        dataDir: dataDir,
        platformID: prefs.getInt(_kPlatformID) ?? 0,
      );
    } catch (e, st) {
      debugPrint('[SessionStore] load failed: $e\n$st');
      return null;
    }
  }

  static Future<void> save(SessionData session) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final credsPayload = jsonEncode({
        'userID': session.userID,
        'imToken': session.imToken,
        'chatToken': session.chatToken,
      });
      await _secureStorage.write(key: _kCredentials, value: credsPayload);
      await prefs.setString(_kUserID, session.userID);
      await prefs.setString(_kChatApiAddr, session.chatApiAddr);
      await prefs.setString(_kApiAddr, session.apiAddr);
      await prefs.setString(_kWsAddr, session.wsAddr);
      await prefs.setString(_kDataDir, session.dataDir);
      await prefs.setInt(_kPlatformID, session.platformID);
      debugPrint('[SessionStore] saved session for userID=${session.userID}');
    } catch (e, st) {
      debugPrint('[SessionStore] save failed: $e\n$st');
    }
  }

  /// 读取上次保存的服务器地址与数据目录（退出登录后保留）。
  static Future<({String chatApiAddr, String apiAddr, String wsAddr, String dataDir})>
      loadServerConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (
        chatApiAddr: prefs.getString(_kChatApiAddr) ?? '',
        apiAddr: prefs.getString(_kApiAddr) ?? '',
        wsAddr: prefs.getString(_kWsAddr) ?? '',
        dataDir: prefs.getString(_kDataDir) ?? '',
      );
    } catch (e) {
      debugPrint('[SessionStore] loadServerConfig failed: $e');
      return (chatApiAddr: '', apiAddr: '', wsAddr: '', dataDir: '');
    }
  }

  /// 仅清除登录凭证与当前账号标识，保留服务器地址配置。
  static Future<void> clear() async {
    try {
      await _secureStorage.delete(key: _kCredentials);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kUserID);
      await prefs.remove(_kPlatformID);
      debugPrint('[SessionStore] cleared session credentials');
    } catch (e, st) {
      debugPrint('[SessionStore] clear failed: $e\n$st');
    }
  }
}
