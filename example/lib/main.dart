import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';
import 'package:openim_chat_uikit_live/openim_chat_uikit_live.dart';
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
  final _chatApiCtrl = TextEditingController(text: 'http://192.168.1.7:10008');
  final _apiCtrl = TextEditingController(text: 'http://192.168.1.7:10002');
  final _wsCtrl = TextEditingController(text: 'ws://192.168.1.7:10001');
  final _areaCodeCtrl = TextEditingController(text: '+86');
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  // Local debug defaults (do not commit real tokens to a public repository).
  final _userIdCtrl = TextEditingController(text: '8214060752');
  final _tokenCtrl = TextEditingController(
    text:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJVc2VySUQiOiI4MjE0MDYwNzUyIiwiUGxhdGZvcm1JRCI6MSwiZXhwIjoxODA1ODk0NzMxLCJpYXQiOjE3OTgxMTg3MjYsImp0aSI6IjBiYzU0YjQ4LTNlZjYtNDY5Yi04MTQ2LWJjYjVmZGI3ZTAxOSJ9.cWo1U9zO4Jd75N3-bcelJ_JWEqJRd_c0-GR0I5giDOM',
  );
  final _dataDirCtrl = TextEditingController(text: Directory.systemTemp.path);

  bool _usePasswordLogin = true;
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

  Future<({String userID, String imToken, String chatToken})> _chatLogin({
    required String chatApiAddr,
    required String areaCode,
    required String phoneNumber,
    required String password,
    required int platformID,
  }) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('$chatApiAddr/account/login');
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
      final passwordMd5 = md5.convert(utf8.encode(password)).toString();
      req.write(jsonEncode({
        'areaCode': areaCode,
        'phoneNumber': phoneNumber,
        'password': passwordMd5,
        'platform': platformID,
      }));
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      if (decoded['errCode'] != 0) {
        throw StateError(
          '${decoded['errCode']} ${decoded['errMsg']} ${decoded['errDlt'] ?? ''}'
              .trim(),
        );
      }
      final data = Map<String, dynamic>.from(decoded['data'] as Map);
      return (
        userID: (data['userID'] ?? '').toString(),
        imToken: (data['imToken'] ?? '').toString(),
        chatToken: (data['chatToken'] ?? '').toString(),
      );
    } finally {
      client.close();
    }
  }

  Future<void> _login() async {
    final chatApiAddr = _chatApiCtrl.text.trim();
    final apiAddr = _apiCtrl.text.trim();
    final wsAddr = _wsCtrl.text.trim();
    final dataDir = _dataDirCtrl.text.trim();
    final platformID = _resolvePlatformID();

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      String userID;
      String imToken;
      String chatToken = '';

      if (_usePasswordLogin) {
        final areaCode = _areaCodeCtrl.text.trim();
        final phone = _phoneCtrl.text.trim();
        final password = _passwordCtrl.text;
        if (chatApiAddr.isEmpty || phone.isEmpty || password.isEmpty) {
          setState(() {
            _error = '请填写 Chat API、手机号和密码';
            _loading = false;
          });
          return;
        }
        final cert = await _chatLogin(
          chatApiAddr: chatApiAddr,
          areaCode: areaCode,
          phoneNumber: phone,
          password: password,
          platformID: platformID,
        );
        userID = cert.userID;
        imToken = cert.imToken;
        chatToken = cert.chatToken;
      } else {
        userID = _userIdCtrl.text.trim();
        imToken = _tokenCtrl.text.trim();
        if (userID.isEmpty || imToken.isEmpty) {
          setState(() {
            _error = '请填写 User ID 和 Token';
            _loading = false;
          });
          return;
        }
      }

      await OpenIM.iMManager.initSDK(
        platformID: platformID,
        apiAddr: apiAddr,
        wsAddr: wsAddr,
        dataDir: dataDir,
        listener: OnConnectListener(),
      );
      await UIKitEventBridge.instance.install();
      await OpenIM.iMManager.login(
        userID: userID,
        token: imToken,
        checkLoginStatus: false,
      );

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => _HomePage(
            chatApiUrl: chatApiAddr,
            chatToken: chatToken,
          ),
        ),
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
    _chatApiCtrl.dispose();
    _apiCtrl.dispose();
    _wsCtrl.dispose();
    _areaCodeCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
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
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('手机号密码')),
              ButtonSegment(value: false, label: Text('IM Token')),
            ],
            selected: {_usePasswordLogin},
            onSelectionChanged: (s) =>
                setState(() => _usePasswordLogin = s.first),
          ),
          const SizedBox(height: 16),
          _field('Chat API', _chatApiCtrl),
          _field('API Addr', _apiCtrl),
          _field('WS Addr', _wsCtrl),
          _field('Data Dir', _dataDirCtrl),
          if (_usePasswordLogin) ...[
            Row(
              children: [
                SizedBox(
                  width: 84,
                  child: _field('区号', _areaCodeCtrl),
                ),
                const SizedBox(width: 8),
                Expanded(child: _field('手机号', _phoneCtrl)),
              ],
            ),
            _field('密码', _passwordCtrl, obscureText: true),
          ] else ...[
            _field('User ID', _userIdCtrl),
            _field('Token', _tokenCtrl, maxLines: 2),
          ],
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

  Widget _field(
    String label,
    TextEditingController ctrl, {
    int maxLines = 1,
    bool obscureText = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: ctrl,
        maxLines: obscureText ? 1 : maxLines,
        obscureText: obscureText,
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
  const _HomePage({
    required this.chatApiUrl,
    required this.chatToken,
  });

  final String chatApiUrl;
  final String chatToken;

  @override
  State<_HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<_HomePage> {
  late final ConversationController _conversationCtrl;
  late final ContactsController _contactsCtrl;
  late final UIKitNotificationHandler _notifier;
  late final CallController _callCtrl;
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
    _callCtrl = CallController(
      eventBridge: UIKitEventBridge.instance,
      fetchCertificate: _fetchRtcCertificate,
      onIncomingCall: (ctrl) {
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => CallPage(controller: ctrl),
          ),
        );
      },
      onResolvePeerInfo: (userID) async {
        final match = _contactsCtrl.friends
            .where((f) => (f.userID ?? f.friendUserID) == userID)
            .firstOrNull;
        final name = match?.remark?.trim().isNotEmpty == true
            ? match!.remark!
            : (match?.nickname?.trim().isNotEmpty == true
                ? match!.nickname!
                : userID);
        return (name: name, avatar: match?.faceURL);
      },
      onError: (err) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('通话失败: $err')),
        );
      },
    )..startListening();
  }

  Future<CallCertificate> _fetchRtcCertificate(
    String roomID,
    String userID,
  ) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('${widget.chatApiUrl}/user/rtc/get_token');
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
      if (widget.chatToken.isNotEmpty) {
        req.headers.set('token', widget.chatToken);
      }
      req.write(jsonEncode({'room': roomID, 'identity': userID}));
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      if (decoded['errCode'] != 0) {
        throw StateError(
          '${decoded['errCode']} ${decoded['errMsg']} ${decoded['errDlt'] ?? ''}'
              .trim(),
        );
      }
      final data = Map<String, dynamic>.from(decoded['data'] as Map);
      return CallCertificate.fromJson(data, roomID: roomID);
    } finally {
      client.close();
    }
  }

  void _startSingleCall({
    required ConversationInfo info,
    required CallType type,
  }) {
    final peerID = info.userID;
    if (peerID == null || peerID.isEmpty) return;
    final peerName = info.showName?.trim().isNotEmpty == true
        ? info.showName!
        : peerID;
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CallPage(controller: _callCtrl),
      ),
    );
    _callCtrl.startCall(
      peerUserID: peerID,
      type: type,
      peerName: peerName,
      peerAvatar: info.faceURL,
    );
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
    _callCtrl.dispose();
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
              onVoiceCallTap: info.isSingleChat && info.userID != null
                  ? () => _startSingleCall(info: info, type: CallType.audio)
                  : null,
              onVideoCallTap: info.isSingleChat && info.userID != null
                  ? () => _startSingleCall(info: info, type: CallType.video)
                  : null,
              onTapMeeting: _openMeetingFromMessage,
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
              onTapAvatar: (msg) {
                final uid = msg.sendID ?? '';
                if (uid.isEmpty || uid == OpenIM.iMManager.userID) return;
                _openUserProfile(
                  FriendInfo(
                    userID: uid,
                    friendUserID: uid,
                    nickname: msg.senderNickname,
                    faceURL: msg.senderFaceUrl,
                  ),
                );
              },
              onTapLink: _openExternalUrl,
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

  Future<({MeetingInfo meeting, CallCertificate cert})> _callMeetingApi({
    required String path,
    required Map<String, dynamic> body,
  }) async {
    final base = widget.chatApiUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty || widget.chatToken.isEmpty) {
      throw StateError('请使用手机号密码登录以获取 chatToken 后再发起/加入会议');
    }
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$base$path'));
      req.headers.contentType = ContentType.json;
      req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
      req.headers.set('token', widget.chatToken);
      req.write(jsonEncode(body));
      final resp = await req.close();
      final text = await resp.transform(utf8.decoder).join();
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['errCode'] != 0) {
        throw StateError('${json['errMsg'] ?? json['errDlt'] ?? 'meeting api error'}');
      }
      final data = Map<String, dynamic>.from(json['data'] as Map);
      final meeting = MeetingInfo.fromDataMap(
        Map<String, dynamic>.from(data['meeting'] as Map),
      );
      final cert = CallCertificate.fromJson(data, roomID: meeting.meetingID);
      return (meeting: meeting, cert: cert);
    } finally {
      client.close();
    }
  }

  Future<void> _endMeetingOnServer(String meetingID) async {
    try {
      final base = widget.chatApiUrl.trim().replaceAll(RegExp(r'/+$'), '');
      if (base.isEmpty || widget.chatToken.isEmpty) return;
      final client = HttpClient();
      try {
        final req = await client.postUrl(Uri.parse('$base/meeting/end'));
        req.headers.contentType = ContentType.json;
        req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
        req.headers.set('token', widget.chatToken);
        req.write(jsonEncode({'meetingID': meetingID}));
        await req.close();
      } finally {
        client.close();
      }
    } catch (_) {}
  }

  void _openMeetingSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.video_call_rounded),
              title: const Text('发起会议'),
              subtitle: const Text('生成 9 位会议号，任何人可凭号加入'),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                _promptStartMeeting();
              },
            ),
            ListTile(
              leading: const Icon(Icons.meeting_room_outlined),
              title: const Text('加入会议'),
              subtitle: const Text('输入会议号直接加入'),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                _promptJoinMeeting();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _promptStartMeeting() async {
    final nav = Navigator.of(context);
    final selfName = OpenIM.iMManager.userInfo.nickname?.trim();
    final defaultTitle =
        '${selfName?.isNotEmpty == true ? selfName! : '我'}的视频会议';
    final result = await showDialog<({String first, String second})>(
      context: context,
      builder: (_) => _TwoFieldDialog(
        title: '发起会议',
        firstHint: '输入会议主题',
        firstInitial: defaultTitle,
        secondHint: '入会密码（可选）',
        confirmLabel: '进入会议',
      ),
    );
    if (result == null || result.first.isEmpty || !mounted) return;

    try {
      final res = await _callMeetingApi(
        path: '/meeting/create',
        body: {'title': result.first, 'password': result.second},
      );
      if (!mounted) return;
      _openMeetingRoom(nav, res.meeting, initialCert: res.cert);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('发起会议失败: $e')));
    }
  }

  Future<void> _promptJoinMeeting() async {
    final nav = Navigator.of(context);
    final result = await showDialog<({String first, String second})>(
      context: context,
      builder: (_) => const _TwoFieldDialog(
        title: '加入会议',
        firstHint: '输入 9 位会议号',
        firstKeyboardType: TextInputType.number,
        secondHint: '入会密码（如有）',
        confirmLabel: '加入',
      ),
    );
    final meetingID = result?.first.replaceAll(' ', '').trim() ?? '';
    final password = result?.second.trim() ?? '';
    if (meetingID.isEmpty || !mounted) return;

    try {
      final res = await _callMeetingApi(
        path: '/meeting/join',
        body: {'meetingID': meetingID, 'password': password},
      );
      if (!mounted) return;
      _openMeetingRoom(nav, res.meeting, initialCert: res.cert);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('加入会议失败: $e')));
    }
  }

  void _openMeetingFromMessage(Message msg) {
    final raw = msg.customElem?.data;
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['customType'] != MeetingInfo.customType) {
        return;
      }
      final data = decoded['data'];
      if (data is! Map) return;
      final meeting = MeetingInfo.fromDataMap(Map<String, dynamic>.from(data));
      if (meeting.meetingID.isEmpty) return;
      _openMeetingRoom(Navigator.of(context), meeting);
    } catch (e) {
      debugPrint('openMeetingFromMessage failed: $e');
    }
  }

  Future<void> _shareMeetingToChat(MeetingController meetingCtrl) async {
    final conversations = await OpenIM.iMManager.conversationManager
        .getConversationListSplit(offset: 0, count: 50);
    if (!mounted) return;
    final target = await showModalBottomSheet<ConversationInfo>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: conversations.length,
          itemBuilder: (_, i) {
            final c = conversations[i];
            final name = c.showName?.trim().isNotEmpty == true
                ? c.showName!
                : c.conversationID;
            return ListTile(
              leading: WeChatAvatar(
                url: c.faceURL,
                name: name,
                size: 36,
                radius: 5,
                isGroup: c.isGroupChat,
              ),
              title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.pop(sheetCtx, c),
            );
          },
        ),
      ),
    );
    if (target == null) return;
    try {
      final meeting = meetingCtrl.meeting;
      final draft = await OpenIM.iMManager.messageManager.createCustomMessage(
        data: jsonEncode(meeting.toCustomPayload()),
        extension: '',
        description: '[会议] ${meeting.title}',
      );
      await OpenIM.iMManager.messageManager.sendMessage(
        message: draft,
        offlinePushInfo: OfflinePushInfo(
          title: '会议邀请',
          desc: meeting.title,
        ),
        userID: target.isSingleChat ? target.userID : null,
        groupID: target.isGroupChat ? target.groupID : null,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('已发送会议邀请'),
            duration: Duration(seconds: 2),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('发送失败: $e')));
    }
  }

  void _openMeetingRoom(
    NavigatorState nav,
    MeetingInfo meeting, {
    CallCertificate? initialCert,
  }) {
    final ctrl = MeetingController(
      meeting: meeting,
      fetchCertificate: (roomID, userID) async {
        if (initialCert != null && initialCert.roomID == roomID) {
          return initialCert;
        }
        final res = await _callMeetingApi(
          path: '/meeting/join',
          body: {'meetingID': roomID},
        );
        return res.cert;
      },
      onError: (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('加入会议失败: $e')));
      },
    );
    nav
        .push(
          MaterialPageRoute(
            builder: (_) => MeetingRoomPage(
              controller: ctrl,
              onShareMeeting: _shareMeetingToChat,
            ),
          ),
        )
        .then((_) {
      if (meeting.creatorUserID == OpenIM.iMManager.userID) {
        _endMeetingOnServer(meeting.meetingID);
      }
      ctrl.dispose();
    });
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

  Future<void> _openJoinGroupDialog() async {
    final nav = Navigator.of(context);
    final result = await showDialog<({String first, String second})>(
      context: context,
      builder: (_) => const _TwoFieldDialog(
        title: '添加群聊',
        firstHint: '输入群ID',
        confirmLabel: '查找',
      ),
    );
    final groupID = result?.first ?? '';
    if (groupID.isEmpty || !mounted) return;
    nav.push(
      MaterialPageRoute(
        builder: (profileCtx) => GroupProfilePage(
          groupID: groupID,
          onEnterChat: (group) {
            Navigator.of(profileCtx).pop();
            _openGroupChat(group);
          },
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
            onCreateGroupTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (createCtx) => CreateGroupPage(
                    friends: _contactsCtrl.friends,
                    onCreated: (group) {
                      Navigator.of(createCtx).pop();
                      _openGroupChat(group);
                    },
                  ),
                ),
              );
            },
            onAddFriendTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AddFriendPage()),
              );
            },
            onAddGroupTap: _openJoinGroupDialog,
            onMeetingTap: _openMeetingSheet,
            onScanTap: () {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    content: Text('请由宿主接入扫码插件'),
                    duration: Duration(seconds: 2),
                  ),
                );
            },
            onSearchTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (searchCtx) => GlobalSearchPage(
                    onTapFriend: (friend) {
                      Navigator.of(searchCtx).pop();
                      _openFriendChat(friend);
                    },
                    onTapGroup: (group) {
                      Navigator.of(searchCtx).pop();
                      _openGroupChat(group);
                    },
                    onTapMessage: (cid, _) async {
                      final list = _conversationCtrl.conversations
                          .where((c) => c.conversationID == cid);
                      final info = list.isNotEmpty
                          ? list.first
                          : await OpenIM.iMManager.conversationManager
                              .getOneConversation(
                              sourceID: cid,
                              sessionType: ConversationType.single,
                            );
                      if (!searchCtx.mounted) return;
                      Navigator.of(searchCtx).pop();
                      _openChat(info);
                    },
                  ),
                ),
              );
            },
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
                MaterialPageRoute(
                  builder: (methodCtx) => AddContactsMethodPage(
                    onAddFriendTap: () {
                      Navigator.of(methodCtx).push(
                        MaterialPageRoute(
                          builder: (_) => const AddFriendPage(),
                        ),
                      );
                    },
                    onCreateGroupTap: () {
                      Navigator.of(methodCtx).push(
                        MaterialPageRoute(
                          builder: (createCtx) => CreateGroupPage(
                            friends: _contactsCtrl.friends,
                            onCreated: (group) {
                              Navigator.of(createCtx).pop();
                              Navigator.of(methodCtx).pop();
                              _openGroupChat(group);
                            },
                          ),
                        ),
                      );
                    },
                    onAddGroupTap: _openJoinGroupDialog,
                    onMeetingTap: _openMeetingSheet,
                    onScanTap: () {
                      ScaffoldMessenger.of(methodCtx)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(
                            content: Text('请由宿主接入扫码插件'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                    },
                  ),
                ),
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
            onTapGroupRequests: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => GroupRequestsPage(
                    onChanged: _conversationCtrl.load,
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
              onTapAbout: () {
                showAboutDialog(
                  context: context,
                  applicationName: 'OpenIM Chat UIKit',
                  applicationVersion: '0.1.0',
                  children: const [
                    Text('基于 Flutter + OpenIM Rust SDK 的微信风格 UIKit 示例。'),
                  ],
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

class _TwoFieldDialog extends StatefulWidget {
  const _TwoFieldDialog({
    required this.title,
    required this.firstHint,
    this.firstInitial = '',
    this.firstKeyboardType,
    this.secondHint,
    required this.confirmLabel,
  });

  final String title;
  final String firstHint;
  final String firstInitial;
  final TextInputType? firstKeyboardType;
  final String? secondHint;
  final String confirmLabel;

  @override
  State<_TwoFieldDialog> createState() => _TwoFieldDialogState();
}

class _TwoFieldDialogState extends State<_TwoFieldDialog> {
  late final TextEditingController _firstCtrl =
      TextEditingController(text: widget.firstInitial);
  late final TextEditingController _secondCtrl = TextEditingController();

  @override
  void dispose() {
    _firstCtrl.dispose();
    _secondCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _firstCtrl,
            autofocus: true,
            keyboardType: widget.firstKeyboardType,
            decoration: InputDecoration(hintText: widget.firstHint),
          ),
          if (widget.secondHint != null) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _secondCtrl,
              decoration: InputDecoration(hintText: widget.secondHint),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, (
            first: _firstCtrl.text.trim(),
            second: _secondCtrl.text.trim(),
          )),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
