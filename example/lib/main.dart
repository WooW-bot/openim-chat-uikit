import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ImagePathResolver.warmUp();
  runApp(const UIKitExampleApp());
}

final ValueNotifier<ThemeMode> _themeMode = ValueNotifier(ThemeMode.system);

class UIKitExampleApp extends StatelessWidget {
  const UIKitExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeMode,
      builder: (_, mode, __) => MaterialApp(
        title: 'OpenIM Chat UIKit',
        themeMode: mode,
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
      ),
    );
  }
}

class _LoginPage extends StatefulWidget {
  const _LoginPage();

  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  final _apiCtrl = TextEditingController(text: 'http://192.168.1.7:10002');
  final _wsCtrl = TextEditingController(text: 'ws://192.168.1.7:10001');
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
  late final ContactsController _contactsCtrl;
  late final UIKitNotificationHandler _notifier;
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();
  final AudioPlayer _ringPlayer = AudioPlayer();
  DateTime? _recordStartedAt;
  String? _recordingPath;
  String? _playingMsgId;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _conversationCtrl = ConversationController(
      eventBridge: UIKitEventBridge.instance,
    );
    _contactsCtrl = ContactsController(eventBridge: UIKitEventBridge.instance);
    _notifier = UIKitNotificationHandler(
      eventBridge: UIKitEventBridge.instance,
      onNotify: (_) => _playMessageRing(),
    )..start();
  }

  Future<void> _playMessageRing() async {
    try {
      await _ringPlayer.setAsset('assets/audio/message_ring.wav');
      await _ringPlayer.seek(Duration.zero);
      await _ringPlayer.play();
      await HapticFeedback.mediumImpact();
    } catch (e) {
      debugPrint('message ring failed: $e');
    }
  }

  @override
  void dispose() {
    _notifier.stop();
    _conversationCtrl.dispose();
    _contactsCtrl.dispose();
    _recorder.dispose();
    _player.dispose();
    _ringPlayer.dispose();
    super.dispose();
  }

  Future<void> _startRecording() async {
    if (!await _recorder.hasPermission()) return;
    final path =
        '${Directory.systemTemp.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    _recordingPath = path;
    _recordStartedAt = DateTime.now();
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc),
      path: path,
    );
  }

  Future<({String path, int duration})?> _stopRecording(bool cancelled) async {
    final startedAt = _recordStartedAt;
    _recordStartedAt = null;
    final path = await _recorder.stop() ?? _recordingPath;
    _recordingPath = null;
    if (path == null || path.isEmpty) return null;

    if (cancelled) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
      return null;
    }

    final secs = startedAt != null
        ? DateTime.now().difference(startedAt).inSeconds
        : 1;
    return (path: path, duration: secs < 1 ? 1 : secs);
  }

  Future<void> _toggleVoicePlay(Message msg) async {
    final id = msg.clientMsgID;
    if (_playingMsgId == id && _player.playing) {
      await _player.stop();
      _playingMsgId = null;
      return;
    }
    final local = msg.soundElem?.soundPath;
    final remote = msg.soundElem?.sourceUrl;
    _playingMsgId = id;
    try {
      if (local != null && local.isNotEmpty && File(local).existsSync()) {
        await _player.setFilePath(local);
      } else if (remote != null && remote.isNotEmpty) {
        await _player.setUrl(remote);
      } else {
        return;
      }
      await _player.play();
    } catch (e) {
      debugPrint('voice play failed: $e');
    }
  }

  int _imgCounter = 0;

  /// Bakes EXIF orientation into pixel data and strips EXIF so servers/peers
  /// that ignore EXIF (or resize without rotating) render upright images.
  Future<String> _normalizeImage(String path) async {
    if (path.toLowerCase().endsWith('.gif')) return path;
    try {
      final outPath =
          '${Directory.systemTemp.path}/norm_${DateTime.now().millisecondsSinceEpoch}_${_imgCounter++}.jpg';
      final result = await FlutterImageCompress.compressAndGetFile(
        path,
        outPath,
        quality: 80,
        minWidth: 1920,
        minHeight: 1920,
        autoCorrectionAngle: true,
        keepExif: false,
        format: CompressFormat.jpeg,
      );
      return result?.path ?? path;
    } catch (e) {
      debugPrint('image normalize failed: $e');
      return path;
    }
  }

  Future<void> _openExternalUrl(String? rawUrl) async {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return;
    final uri = Uri.tryParse(trimmed);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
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
              initialDraft: info.draftText,
              onPickImages: () async {
                final picked = await ImagePicker().pickMultiImage(
                  maxWidth: 1920,
                  imageQuality: 80,
                );
                return Future.wait(
                  picked.map((e) => _normalizeImage(e.path)),
                );
              },
              onTakePhoto: () async {
                final picked = await ImagePicker().pickImage(
                  source: ImageSource.camera,
                  maxWidth: 1920,
                  imageQuality: 80,
                );
                if (picked == null) return null;
                return _normalizeImage(picked.path);
              },
              onPickLocation: () => _showMockLocationDialog(context),
              onPickFile: () async {
                final res = await FilePicker.platform.pickFiles();
                final file = res?.files.singleOrNull;
                final path = file?.path;
                if (path == null || path.isEmpty) return null;
                return (path: path, name: file!.name);
              },
              onTapCard: (card) {
                final uid = card.userID ?? '';
                if (uid.isEmpty) return;
                _openUserProfile(
                  FriendInfo(
                    userID: uid,
                    friendUserID: uid,
                    nickname: card.nickname,
                    faceURL: card.faceURL,
                  ),
                );
              },
              onRecordStart: _startRecording,
              onRecordStop: _stopRecording,
              onTapVoice: _toggleVoicePlay,
              onTapFile: (msg) => _openExternalUrl(msg.fileElem?.sourceUrl),
              onTapVideo: (msg) => _openExternalUrl(msg.videoElem?.videoUrl),
              onMoreTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ChatSettingsPage(
                      conversation: info,
                      availableFriends: _contactsCtrl.friends,
                      onChanged: _conversationCtrl.load,
                      onCleared: () {
                        chatCtrl.loadInitial();
                        _conversationCtrl.load();
                      },
                      onLeftGroup: () {
                        _conversationCtrl.load();
                        Navigator.of(context).pop();
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        )
        .then((_) => chatCtrl.dispose());
  }

  Future<void> _openFriendChat(FriendInfo friend) async {
    final targetID = friend.userID ?? friend.friendUserID;
    if (targetID == null || targetID.isEmpty) return;
    final info = await OpenIM.iMManager.conversationManager.getOneConversation(
      sourceID: targetID,
      sessionType: ConversationType.single,
    );
    if (!mounted) return;
    _openChat(info);
  }

  Future<({double latitude, double longitude, String description})?>
      _showMockLocationDialog(BuildContext context) {
    final nameCtrl = TextEditingController(text: '示例位置');
    final addrCtrl = TextEditingController(text: '39.90420, 116.40740');
    return showDialog<({double latitude, double longitude, String description})>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('发送位置'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              TextField(
                controller: addrCtrl,
                decoration: const InputDecoration(labelText: '地址'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                final desc = jsonEncode({
                  'name': nameCtrl.text.trim(),
                  'addr': addrCtrl.text.trim(),
                });
                Navigator.pop(dialogContext, (
                  latitude: 39.9042,
                  longitude: 116.4074,
                  description: desc,
                ));
              },
              child: const Text('发送'),
            ),
          ],
        );
      },
    ).whenComplete(() {
      nameCtrl.dispose();
      addrCtrl.dispose();
    });
  }

  void _openUserProfile(FriendInfo friend) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UserProfilePage(
          friend: friend,
          onSendMessage: () {
            Navigator.of(context).pop();
            _openFriendChat(friend);
          },
          onUpdated: _contactsCtrl.load,
          onDeleted: _contactsCtrl.load,
        ),
      ),
    );
  }

  Future<void> _openGroupChat(GroupInfo group) async {
    final info = await OpenIM.iMManager.conversationManager.getOneConversation(
      sourceID: group.groupID,
      sessionType: ConversationType.superGroup,
    );
    if (!mounted) return;
    _openChat(info);
  }

  Future<void> _logout() async {
    await OpenIM.iMManager.logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const _LoginPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);

    return Scaffold(
      body: IndexedStack(
        index: _tabIndex,
        children: [
          ConversationListPage(
            controller: _conversationCtrl,
            onTapConversation: _openChat,
          ),
          ContactsPage(
            controller: _contactsCtrl,
            onTapFriend: _openUserProfile,
            onSearchTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ContactSearchPage(
                    friends: _contactsCtrl.friends,
                    onTapFriend: (friend) {
                      Navigator.of(context).pop();
                      _openUserProfile(friend);
                    },
                  ),
                ),
              );
            },
            onAddTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AddFriendPage()),
              );
            },
            onTapNewFriends: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => FriendRequestsPage(
                    onHandled: () {
                      _contactsCtrl.load();
                      _contactsCtrl.friendApplicationCount.value = 0;
                    },
                  ),
                ),
              );
            },
            onTapGroups: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => GroupListPage(
                    onTapGroup: (group) {
                      Navigator.of(context).pop();
                      _openGroupChat(group);
                    },
                    onCreateGroupTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CreateGroupPage(
                            friends: _contactsCtrl.friends,
                            onCreated: (group) {
                              Navigator.of(context).pop();
                              Navigator.of(context).pop();
                              _openGroupChat(group);
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: _themeMode,
            builder: (_, mode, __) => MePage(
              userInfo: OpenIM.iMManager.userInfo,
              themeMode: mode,
              onThemeModeChanged: (next) => _themeMode.value = next,
              onTapProfile: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => EditProfilePage(
                      userInfo: OpenIM.iMManager.userInfo,
                      onSaved: () {
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                );
              },
              onTapBlacklist: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => BlacklistPage(
                      onChanged: _contactsCtrl.load,
                    ),
                  ),
                );
              },
              onLogout: _logout,
            ),
          ),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: theme.dividerColor, width: 0.5),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: _tabIndex,
          onTap: (index) => setState(() => _tabIndex = index),
          backgroundColor: theme.inputBarBackground,
          selectedItemColor: theme.primaryColor,
          unselectedItemColor: theme.secondaryTextColor,
          elevation: 0,
          selectedFontSize: 11,
          unselectedFontSize: 11,
          items: [
            BottomNavigationBarItem(
              icon: ValueListenableBuilder<int>(
                valueListenable: _conversationCtrl.totalUnread,
                builder: (_, count, __) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.chat_bubble_outline_rounded),
                    if (count > 0)
                      Positioned(
                        top: -4,
                        right: -10,
                        child: UnreadBadge(count: count),
                      ),
                  ],
                ),
              ),
              activeIcon: ValueListenableBuilder<int>(
                valueListenable: _conversationCtrl.totalUnread,
                builder: (_, count, __) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.chat_bubble_rounded),
                    if (count > 0)
                      Positioned(
                        top: -4,
                        right: -10,
                        child: UnreadBadge(count: count),
                      ),
                  ],
                ),
              ),
              label: '消息',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.contacts_outlined),
              activeIcon: Icon(Icons.contacts_rounded),
              label: '通讯录',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.person_outline_rounded),
              activeIcon: Icon(Icons.person_rounded),
              label: '我',
            ),
          ],
        ),
      ),
    );
  }
}
