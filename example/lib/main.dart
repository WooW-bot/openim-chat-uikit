import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:image_picker/image_picker.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const UIKitExampleApp());
}

class UIKitExampleApp extends StatelessWidget {
  const UIKitExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OpenIM Chat UIKit',
      theme: ThemeData(
        brightness: Brightness.light,
        colorSchemeSeed: ChatThemeData.light.primaryColor,
        extensions: const [ChatThemeData.light],
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: ChatThemeData.dark.primaryColor,
        extensions: const [ChatThemeData.dark],
      ),
      home: const _LoginPage(),
    );
  }
}

class _LoginPage extends StatefulWidget {
  const _LoginPage();

  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  final _apiCtrl = TextEditingController(text: 'http://127.0.0.1:10002');
  final _wsCtrl = TextEditingController(text: 'ws://127.0.0.1:10001');
  // Local debug defaults (do not commit real tokens to a public repository).
  final _userIdCtrl = TextEditingController(text: '8214060752');
  final _tokenCtrl = TextEditingController(
    text:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJVc2VySUQiOiI4MjE0MDYwNzUyIiwiUGxhdGZvcm1JRCI6MSwiZXhwIjoxODA1ODk0NzMxLCJpYXQiOjE3OTgxMTg3MjYsImp0aSI6IjBiYzU0YjQ4LTNlZjYtNDY5Yi04MTQ2LWJjYjVmZGI3ZTAxOSJ9.cWo1U9zO4Jd75N3-bcelJ_JWEqJRd_c0-GR0I5giDOM',
  );
  final _dataDirCtrl = TextEditingController(text: Directory.systemTemp.path);

  bool _loading = false;
  String? _error;

  int _resolvePlatformID() {
    if (Platform.isIOS) return IMPlatform.ios;
    if (Platform.isAndroid) return IMPlatform.android;
    if (Platform.isMacOS) return IMPlatform.xos;
    if (Platform.isWindows) return IMPlatform.windows;
    if (Platform.isLinux) return IMPlatform.linux;
    return IMPlatform.web;
  }

  Future<void> _login() async {
    final apiAddr = _apiCtrl.text.trim();
    final wsAddr = _wsCtrl.text.trim();
    final userID = _userIdCtrl.text.trim();
    final token = _tokenCtrl.text.trim();
    final dataDir = _dataDirCtrl.text.trim();

    if (userID.isEmpty || token.isEmpty) {
      setState(() => _error = '请填写 User ID 和 Token');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await OpenIM.iMManager.initSDK(
        platformID: _resolvePlatformID(),
        apiAddr: apiAddr,
        wsAddr: wsAddr,
        dataDir: dataDir,
        listener: OnConnectListener(),
      );
      await UIKitEventBridge.instance.install();
      await OpenIM.iMManager.login(userID: userID, token: token);

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const _HomePage()),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _apiCtrl.dispose();
    _wsCtrl.dispose();
    _userIdCtrl.dispose();
    _tokenCtrl.dispose();
    _dataDirCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);

    return Scaffold(
      backgroundColor: theme.pageBackground,
      appBar: AppBar(title: const Text('登录 OpenIM')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _field('API Addr', _apiCtrl),
          _field('WS Addr', _wsCtrl),
          _field('Data Dir', _dataDirCtrl),
          _field('User ID', _userIdCtrl),
          _field('Token', _tokenCtrl, maxLines: 2),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: theme.dangerColor)),
          ],
          const SizedBox(height: 20),
          SizedBox(
            height: 44,
            child: ElevatedButton(
              onPressed: _loading ? null : _login,
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.primaryColor,
                foregroundColor: Colors.white,
              ),
              child: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('登录'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl, {int maxLines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: ctrl,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
        ),
      ),
    );
  }
}

class _HomePage extends StatefulWidget {
  const _HomePage();

  @override
  State<_HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<_HomePage> {
  late final ConversationController _conversationCtrl;

  @override
  void initState() {
    super.initState();
    _conversationCtrl = ConversationController(
      eventBridge: UIKitEventBridge.instance,
    );
  }

  @override
  void dispose() {
    _conversationCtrl.dispose();
    super.dispose();
  }

  void _openChat(ConversationInfo info) {
    _conversationCtrl.markRead(info.conversationID);
    final chatCtrl = ChatController(
      conversationID: info.conversationID,
      userID: info.userID,
      groupID: info.groupID,
      eventBridge: UIKitEventBridge.instance,
    );
    final title = info.showName?.trim().isNotEmpty == true
        ? info.showName!
        : (info.userID ?? info.groupID ?? info.conversationID);

    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => ChatPage(
              controller: chatCtrl,
              title: title,
              onPickImage: () async {
                final picked = await ImagePicker().pickImage(
                  source: ImageSource.gallery,
                );
                return picked?.path;
              },
            ),
          ),
        )
        .then((_) => chatCtrl.dispose());
  }

  @override
  Widget build(BuildContext context) {
    return ConversationListPage(
      controller: _conversationCtrl,
      onTapConversation: _openChat,
    );
  }
}
