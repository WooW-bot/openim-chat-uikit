import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_openim_sdk_rust/flutter_openim_sdk_rust.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';
import 'package:openim_chat_uikit_live/openim_chat_uikit_live.dart';
import 'package:record/record.dart';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

import 'im_bootstrap.dart';
import 'login_page.dart';
import 'session_store.dart';
import 'video_player_page.dart';
import 'wechat_image_picker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  await ImagePathResolver.warmUp();
  runApp(const UIKitExampleApp());
}

final ValueNotifier<ThemeMode> _themeMode = ValueNotifier(ThemeMode.system);
final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

bool _handlingInvalidSession = false;
bool _isOnLoginPage = false;

Widget _buildLoginPage({String? notice}) {
  _isOnLoginPage = true;
  return LoginPage(
    onSessionInvalidated: _handleSessionInvalidated,
    initialNotice: notice,
    homeBuilder: (chatApiAddr, chatToken) {
      _isOnLoginPage = false;
      return _HomePage(
        chatApiAddr: chatApiAddr,
        chatToken: chatToken,
      );
    },
  );
}

Future<void> _resetToLoginPage({
  required String reason,
  String? notice,
}) async {
  await SessionStore.clear();
  try {
    await OpenIM.iMManager.logout();
  } catch (e) {
    debugPrint('[$reason] sdk logout failed: $e');
  }
  _navigatorKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => _buildLoginPage(notice: notice)),
    (_) => false,
  );
}

Future<void> _handleSessionInvalidated() async {
  if (_handlingInvalidSession || _isOnLoginPage) return;
  _handlingInvalidSession = true;
  try {
    await _resetToLoginPage(
      reason: 'SessionInvalidated',
      notice: '登录状态已失效（Token 过期或已在其他设备登录），请重新登录',
    );
  } finally {
    _handlingInvalidSession = false;
  }
}

class UIKitExampleApp extends StatelessWidget {
  const UIKitExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeMode,
      builder: (_, mode, __) => MaterialApp(
        navigatorKey: _navigatorKey,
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
        home: const _AutoLoginGate(),
      ),
    );
  }
}

class _AutoLoginGate extends StatefulWidget {
  const _AutoLoginGate();

  @override
  State<_AutoLoginGate> createState() => _AutoLoginGateState();
}

class _AutoLoginGateState extends State<_AutoLoginGate> {
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _tryRestoreSession();
  }

  Future<void> _tryRestoreSession() async {
    final session = await SessionStore.load();
    if (!mounted) return;
    if (session == null) {
      debugPrint('[AutoLogin] no saved session, showing LoginPage');
      setState(() => _checking = false);
      return;
    }

    // WeChat-style instant entry: navigate straight to HomePage with zero
    // blocking splash spinner and restore the IM session in the background.
    _isOnLoginPage = false;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => _HomePage(
          chatApiAddr: session.chatApiAddr,
          chatToken: session.chatToken,
          pendingSession: session,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_checking) {
      return _buildLoginPage();
    }
    return Scaffold(
      backgroundColor: ChatThemeData.of(context).pageBackground,
    );
  }
}

class _HomePage extends StatefulWidget {
  const _HomePage({
    required this.chatApiAddr,
    required this.chatToken,
    this.pendingSession,
  });

  final String chatApiAddr;
  final String chatToken;
  final SessionData? pendingSession;

  @override
  State<_HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<_HomePage> with WidgetsBindingObserver {
  static const _tokenErrorCodes = <int>[
    SDKErrorCode.tokenHasExpired,
    SDKErrorCode.tokenInvalid,
    SDKErrorCode.tokenFormatError,
    SDKErrorCode.tokenHasNotYetTakenEffect,
    SDKErrorCode.unknownTokenError,
    SDKErrorCode.thekickedOutTokenIsInvalid,
    SDKErrorCode.tokenNotExist,
  ];

  late final ConversationController _conversationCtrl;
  late final ContactsController _contactsCtrl;
  late final UIKitNotificationHandler _notifier;
  late final CallController _callCtrl;
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();
  final AudioPlayer _ringPlayer = AudioPlayer();
  DateTime? _recordStartedAt;
  String? _recordingPath;
  final ValueNotifier<String?> _playingVoiceId = ValueNotifier<String?>(null);
  StreamSubscription<PlayerState>? _playerStateSub;
  int _voicePlayToken = 0;
  Timer? _callRingTimer;
  Timer? _liveRoomsTimer;
  StreamSubscription<Message>? _liveSignalSub;
  Map<String, Map<String, dynamic>> _liveGroupRooms = const {};
  bool _isCallRinging = false;
  int _tabIndex = 0;
  String? _statusBannerText;
  bool _statusBannerIsError = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _playerStateSub = _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed &&
          _playingVoiceId.value != null) {
        _playingVoiceId.value = null;
      }
    });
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
        _openCallPage(ctrl);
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
      onBusyLine: (_) {
        if (!mounted) return;
        showWeChatToast(
          context,
          '对方忙线中，请稍后再拨',
          icon: Icons.phone_disabled_rounded,
        );
      },
      onOtherDeviceHandled: (accepted) {
        if (!mounted) return;
        showWeChatToast(
          context,
          accepted ? '已在其他设备接听' : '已在其他设备拒绝',
        );
      },
      onNotice: (message) {
        if (!mounted) return;
        showWeChatToast(context, message);
      },
      onError: (err) {
        if (!mounted) return;
        final lower = err.toString().toLowerCase();
        final isPermError = lower.contains('notallowederror') ||
            lower.contains('permission') ||
            lower.contains('denied');
        final friendly = isPermError
            ? '未获得麦克风或摄像头权限，请在系统设置中开启'
            : '通话失败: $err';
        showWeChatToast(
          context,
          friendly,
          icon: Icons.error_outline_rounded,
          duration: const Duration(milliseconds: 2600),
        );
      },
    )
      ..addListener(_syncCallRing)
      ..startListening();
    unawaited(_refreshLiveGroupRooms());
    _liveSignalSub = UIKitEventBridge.instance.newMessages.listen((msg) {
      final signal = MessageFormatter.parseGroupLiveSignal(msg);
      if (signal == null || !mounted) return;
      final next = Map<String, Map<String, dynamic>>.from(_liveGroupRooms);
      if (signal.status == 'ongoing') {
        next[signal.groupID] = {
          'meetingID': signal.meetingID,
          'groupID': signal.groupID,
          'title': signal.title,
          'kind': signal.kind,
          'status': 'ongoing',
        };
        setState(() => _liveGroupRooms = next);
      } else if (signal.status == 'ended') {
        final cur = next[signal.groupID];
        if (cur != null && cur['meetingID'] == signal.meetingID) {
          next.remove(signal.groupID);
          setState(() => _liveGroupRooms = next);
        }
      }
    });
    _liveRoomsTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(_refreshLiveGroupRooms()),
    );

    final pending = widget.pendingSession;
    if (pending != null) {
      _statusBannerText = '正在连接…';
      _statusBannerIsError = false;
      unawaited(_restoreSessionInBackground(pending));
    }
  }

  Future<void> _restoreSessionInBackground(SessionData session) async {
    try {
      final dataDir = session.dataDir.isNotEmpty
          ? session.dataDir
          : await SessionStore.defaultDataDir();
      debugPrint(
        '[AutoLogin] restoring userID=${session.userID} dataDir=$dataDir',
      );
      await initAndLoginIM(
        userID: session.userID,
        imToken: session.imToken,
        apiAddr: session.apiAddr,
        wsAddr: session.wsAddr,
        dataDir: dataDir,
        platformID: session.platformID,
        onSessionInvalidated: _handleSessionInvalidated,
      );
      if (!mounted) return;
      setState(() => _statusBannerText = null);
      unawaited(_conversationCtrl.load());
      unawaited(_contactsCtrl.load());
      debugPrint('[AutoLogin] restored successfully');
    } catch (e, st) {
      final msg = e.toString();
      final isTokenError = _tokenErrorCodes
          .any((code) => RegExp('\\b$code\\b').hasMatch(msg));
      debugPrint(
        '[AutoLogin] restore failed (isTokenError=$isTokenError): $e\n$st',
      );
      if (!mounted) return;
      if (isTokenError) {
        await SessionStore.clear();
        await _resetToLoginPage(reason: '登录已过期，请重新登录');
      } else {
        setState(() {
          _statusBannerText = '当前网络不可用，请检查网络设置';
          _statusBannerIsError = true;
        });
      }
    }
  }

  Future<CallCertificate> _fetchRtcCertificate(
    String roomID,
    String userID,
  ) async {
    final base = widget.chatApiAddr.trim().replaceAll(RegExp(r'/+$'), '');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('$base/user/rtc/get_token');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 10));
      req.headers.contentType = ContentType.json;
      req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
      if (widget.chatToken.isNotEmpty) {
        req.headers.set('token', widget.chatToken);
      }
      req.write(jsonEncode({'room': roomID, 'identity': userID}));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      final body = await resp
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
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
    if (_callCtrl.isBusy) {
      showWeChatToast(
        context,
        '当前正在通话中',
        icon: Icons.phone_in_talk_rounded,
      );
      return;
    }
    final peerName = info.showName?.trim().isNotEmpty == true
        ? info.showName!
        : peerID;
    unawaited(_callCtrl.startCall(
      peerUserID: peerID,
      type: type,
      peerName: peerName,
      peerAvatar: info.faceURL,
    ));
    _openCallPage(_callCtrl);
  }

  void _openCallPage(CallController ctrl) {
    CallFloatingWindow.hide();
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (pageCtx) => CallPage(
          controller: ctrl,
          onMinimize: () {
            Navigator.of(pageCtx).pop();
            CallFloatingWindow.show(
              context,
              controller: ctrl,
              onTapRestore: () {
                if (mounted) _openCallPage(ctrl);
              },
            );
          },
        ),
      ),
    );
  }

  void _syncCallRing() {
    final state = _callCtrl.state;
    if (state == CallState.incoming) {
      _startCallRinging(vibrate: true);
    } else if (state == CallState.calling) {
      _startCallRinging(vibrate: false);
    } else {
      _stopCallRinging();
    }
  }

  void _startCallRinging({required bool vibrate}) {
    if (_isCallRinging || !mounted) return;
    _isCallRinging = true;
    unawaited(_stopVoicePlay());
    unawaited(_startLoopingLiveRing());
    if (vibrate) {
      unawaited(HapticFeedback.heavyImpact());
      _callRingTimer?.cancel();
      _callRingTimer = Timer.periodic(const Duration(milliseconds: 2200), (_) {
        if (!_isCallRinging || !mounted) {
          _stopCallRinging();
          return;
        }
        unawaited(HapticFeedback.heavyImpact());
      });
    }
  }

  void _stopCallRinging() {
    if (!_isCallRinging && _callRingTimer == null) return;
    _isCallRinging = false;
    _callRingTimer?.cancel();
    _callRingTimer = null;
    unawaited(_ringPlayer.setLoopMode(LoopMode.off).catchError((_) {}));
    unawaited(_ringPlayer.stop().catchError((_) {}));
  }

  Future<void> _startLoopingLiveRing() async {
    try {
      await _ringPlayer.setAsset('assets/audio/live_ring.wav');
      await _ringPlayer.setLoopMode(LoopMode.one);
      await _ringPlayer.seek(Duration.zero);
      await _ringPlayer.play();
    } catch (e) {
      debugPrint('call ring failed: $e');
    }
  }

  Future<void> _playMessageRing() async {
    if (_callCtrl.isBusy) return;
    try {
      await _ringPlayer.setLoopMode(LoopMode.off);
      await _ringPlayer.setAsset('assets/audio/message_ring.wav');
      await _ringPlayer.seek(Duration.zero);
      await _ringPlayer.play();
      await HapticFeedback.mediumImpact();
    } catch (e) {
      debugPrint('message ring failed: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_handleAppResumed());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_stopVoicePlay());
      unawaited(
        OpenIM.iMManager
            .setAppBackgroundStatus(isBackground: true)
            .catchError((_) {}),
      );
    }
  }

  Future<void> _handleAppResumed() async {
    try {
      await OpenIM.iMManager.setAppBackgroundStatus(isBackground: false);
      await OpenIM.iMManager.networkStatusChanged();
    } catch (_) {}
    if (mounted) {
      unawaited(_conversationCtrl.load());
    }
  }

  @override
  void dispose() {
    CallFloatingWindow.hide();
    WidgetsBinding.instance.removeObserver(this);
    _liveRoomsTimer?.cancel();
    _liveSignalSub?.cancel();
    _stopCallRinging();
    _callCtrl.removeListener(_syncCallRing);
    _notifier.stop();
    _callCtrl.dispose();
    _conversationCtrl.dispose();
    _contactsCtrl.dispose();
    _playerStateSub?.cancel();
    _playingVoiceId.dispose();
    _recorder.dispose();
    _player.dispose();
    _ringPlayer.dispose();
    super.dispose();
  }

  Future<bool> _checkRecordPermission() async {
    final granted = await _recorder.hasPermission();
    if (!granted && mounted) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('未获得麦克风权限，请在系统设置中开启'),
            duration: Duration(seconds: 2),
          ),
        );
    }
    return granted;
  }

  Future<void> _startRecording() async {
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
    final recordedPath = _recordingPath;
    if (startedAt == null && recordedPath == null) return null;
    _recordStartedAt = null;
    final path = await _recorder.stop() ?? recordedPath;
    _recordingPath = null;
    if (path == null || path.isEmpty) return null;

    final elapsedMs = startedAt != null
        ? DateTime.now().difference(startedAt).inMilliseconds
        : 0;
    final tooShort = elapsedMs < 1000;

    if (cancelled || tooShort) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
      if (!cancelled && tooShort && mounted) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('说话时间太短'),
              duration: Duration(milliseconds: 1200),
            ),
          );
      }
      return null;
    }

    final secs = (elapsedMs / 1000).round().clamp(1, 60);
    return (path: path, duration: secs);
  }

  Future<void> _stopVoicePlay() async {
    _voicePlayToken++;
    _playingVoiceId.value = null;
    try {
      await _player.stop();
    } catch (_) {}
  }

  Future<void> _toggleVoicePlay(Message msg) async {
    final id = msg.clientMsgID;
    if (id != null && _playingVoiceId.value == id) {
      await _stopVoicePlay();
      return;
    }
    final local = msg.soundElem?.soundPath;
    final remote = msg.soundElem?.sourceUrl;
    final token = ++_voicePlayToken;
    _playingVoiceId.value = id;
    try {
      await _player.stop();
      if (token != _voicePlayToken) return;
      final localExists =
          local != null && local.isNotEmpty && await File(local).exists();
      debugPrint(
        '[VoicePlay] id=$id local=$local exists=$localExists remote=$remote',
      );
      if (token != _voicePlayToken) return;
      if (localExists) {
        await _player.setFilePath(local);
      } else if (remote != null && remote.isNotEmpty) {
        await _player.setUrl(remote);
      } else {
        if (token == _voicePlayToken) _playingVoiceId.value = null;
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('语音文件不可用'),
                duration: Duration(seconds: 2),
              ),
            );
        }
        return;
      }
      if (token != _voicePlayToken) return;
      _playingVoiceId.value = id;
      await _player.play();
    } catch (e) {
      if (token == _voicePlayToken) _playingVoiceId.value = null;
      debugPrint('voice play failed: $e');
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('语音播放失败'),
              duration: Duration(seconds: 2),
            ),
          );
      }
    }
  }

  int _imgCounter = 0;

  /// Bakes EXIF orientation into pixel data and strips EXIF so servers/peers
  /// that ignore EXIF (or resize without rotating) render upright images.
  Future<String> _normalizeImage(String path) async {
    final lower = path.toLowerCase();
    if (lower.endsWith('.gif')) return path;
    final isPng = lower.endsWith('.png');
    try {
      final ext = isPng ? 'png' : 'jpg';
      final outPath =
          '${Directory.systemTemp.path}/norm_${DateTime.now().millisecondsSinceEpoch}_${_imgCounter++}.$ext';
      final result = await FlutterImageCompress.compressAndGetFile(
        path,
        outPath,
        quality: 80,
        minWidth: 1920,
        minHeight: 1920,
        autoCorrectionAngle: true,
        keepExif: false,
        format: isPng ? CompressFormat.png : CompressFormat.jpeg,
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

  Future<({String snapshotPath, int duration})> _extractVideoMeta(
    String videoPath,
  ) async {
    String snapshotPath = '';
    int duration = 0;
    try {
      final dest =
          '${Directory.systemTemp.path}/vthumb_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final ok = await FcNativeVideoThumbnail().getVideoThumbnail(
        srcFile: videoPath,
        destFile: dest,
        width: 480,
        height: 480,
        format: 'jpeg',
        quality: 75,
      );
      if (ok && File(dest).existsSync()) {
        snapshotPath = dest;
      }
    } catch (e) {
      debugPrint('video thumbnail failed: $e');
    }
    try {
      final ctrl = VideoPlayerController.file(File(videoPath));
      try {
        await ctrl.initialize();
        duration = ctrl.value.duration.inSeconds;
      } finally {
        await ctrl.dispose();
      }
    } catch (e) {
      debugPrint('video duration read failed: $e');
    }
    return (snapshotPath: snapshotPath, duration: duration);
  }

  Future<void> _saveImageToGallery(ImageViewerItem item) async {
    try {
      const requestOption = PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: RequestType.image,
          mediaLocation: false,
        ),
      );
      final permission = await PhotoManager.requestPermissionExtend(
        requestOption: requestOption,
      );
      if (!permission.hasAccess) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text('需要相册权限才能保存图片'),
              action: SnackBarAction(
                label: '去设置',
                onPressed: PhotoManager.openSetting,
              ),
            ),
          );
        return;
      }

      final Uint8List bytes;
      final localPath = item.localPath;
      if (localPath != null &&
          localPath.isNotEmpty &&
          File(localPath).existsSync()) {
        bytes = await File(localPath).readAsBytes();
      } else if (item.url.isNotEmpty) {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 15);
        try {
          final req = await client.getUrl(Uri.parse(item.url));
          final res = await req.close();
          if (res.statusCode != HttpStatus.ok) {
            throw HttpException('HTTP ${res.statusCode}');
          }
          bytes = await consolidateHttpClientResponseBytes(res);
        } finally {
          client.close();
        }
      } else {
        throw StateError('no image source');
      }

      final name = 'img_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await PhotoManager.editor.saveImage(bytes, filename: name);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('已保存到系统相册'),
            duration: Duration(seconds: 2),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('保存失败: $e')));
    }
  }

  void _openChat(ConversationInfo info, {Message? initialJumpMessage}) {
    final initialUnreadCount = info.unreadCount;
    final initialGroupAtType = info.groupAtType ?? GroupAtType.atNormal;
    _conversationCtrl.markRead(info.conversationID);
    final chatCtrl = ChatController(
      conversationID: info.conversationID,
      userID: info.userID,
      groupID: info.groupID,
      eventBridge: UIKitEventBridge.instance,
    );
    if (initialJumpMessage != null) {
      chatCtrl.requestJumpToMessage(initialJumpMessage);
    }
    final title = info.showName?.trim().isNotEmpty == true
        ? info.showName!
        : (info.userID ?? info.groupID ?? info.conversationID);

    final gid = info.isGroupChat ? (info.groupID ?? '') : '';
    final activeRoomNotifier =
        gid.isNotEmpty ? ValueNotifier<Map<String, dynamic>?>(null) : null;
    StreamSubscription<Message>? roomCardSub;
    Timer? roomPollTimer;
    var chatClosed = false;
    Future<void> refreshActiveRoom() async {
      if (chatClosed || gid.isEmpty || activeRoomNotifier == null) return;
      final list = await _fetchLiveMeetings('', groupID: gid);
      if (chatClosed) return;
      activeRoomNotifier.value = list.isNotEmpty ? list.first : null;
    }

    if (gid.isNotEmpty) {
      unawaited(refreshActiveRoom());
      roomPollTimer = Timer.periodic(
        const Duration(seconds: 60),
        (_) => unawaited(refreshActiveRoom()),
      );
      roomCardSub = UIKitEventBridge.instance.newMessages.listen((msg) {
        final signal = MessageFormatter.parseGroupLiveSignal(msg);
        if (signal != null && signal.groupID == gid && !chatClosed) {
          if (signal.status == 'ongoing') {
            activeRoomNotifier?.value = {
              'meetingID': signal.meetingID,
              'groupID': signal.groupID,
              'title': signal.title,
              'kind': signal.kind,
              'status': 'ongoing',
            };
          } else if (signal.status == 'ended') {
            final cur = activeRoomNotifier?.value;
            if (cur != null && cur['meetingID'] == signal.meetingID) {
              activeRoomNotifier?.value = null;
            }
          }
          return;
        }
        if (msg.groupID != gid || msg.contentType != MessageType.custom) return;
        final raw = msg.customElem?.data;
        if (raw == null || raw.isEmpty) return;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map &&
              (decoded['customType'] == MeetingInfo.customType ||
                  decoded['customType'] == VoiceRoomInfo.customType)) {
            unawaited(refreshActiveRoom());
          }
        } catch (_) {}
      });
    }

    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => ChatPage(
              controller: chatCtrl,
              title: title,
              initialDraft: info.draftText,
              initialUnreadCount: initialUnreadCount,
              initialGroupAtType: initialGroupAtType,
              onPickImages: () async {
                final res = await pickWeChatImages(context);
                if (res == null) return const [];
                final out = <String>[];
                for (final asset in res.assets) {
                  final file =
                      res.sendOriginal ? await asset.originFile : await asset.file;
                  if (file == null) continue;
                  out.add(
                    res.sendOriginal
                        ? file.path
                        : await _normalizeImage(file.path),
                  );
                }
                return out;
              },
              onSaveImage: _saveImageToGallery,
              onTakePhoto: () async {
                final isVideo = await showWeChatActionSheet<bool>(
                  context: context,
                  items: const [
                    WeChatActionSheetItem(label: '拍照', value: false),
                    WeChatActionSheetItem(label: '录视频', value: true),
                  ],
                );
                if (isVideo == null) return null;
                if (isVideo) {
                  final picked = await ImagePicker().pickVideo(
                    source: ImageSource.camera,
                    maxDuration: const Duration(minutes: 5),
                  );
                  if (picked == null) return null;
                  final ext = picked.path.contains('.')
                      ? picked.path.split('.').last.toLowerCase()
                      : 'mp4';
                  final meta = await _extractVideoMeta(picked.path);
                  unawaited(
                    chatCtrl.sendVideo(
                      videoPath: picked.path,
                      videoType: ext,
                      duration: meta.duration,
                      snapshotPath: meta.snapshotPath,
                    ),
                  );
                  return null;
                }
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
              onMeetingTap: gid.isNotEmpty
                  ? () => _openGroupRoomSheet(
                        groupID: gid,
                        groupName: title,
                        onRoomChanged: refreshActiveRoom,
                      )
                  : null,
              topBanner: activeRoomNotifier != null
                  ? ValueListenableBuilder<Map<String, dynamic>?>(
                      valueListenable: activeRoomNotifier,
                      builder: (_, room, __) {
                        if (room == null) return const SizedBox.shrink();
                        final isVoice = room['kind'] == 'voice_room';
                        final accent = isVoice
                            ? const Color(0xFF07C160)
                            : const Color(0xFF10AEFF);
                        final roomTitle = (room['title'] ??
                                (isVoice ? '语音房' : '视频会议'))
                            .toString();
                        return Material(
                          color: accent.withValues(alpha: 0.12),
                          child: InkWell(
                            onTap: () {
                              if (isVoice) {
                                _openVoiceRoom(
                                  Navigator.of(context),
                                  VoiceRoomInfo.fromDataMap(room),
                                  onClosed: refreshActiveRoom,
                                );
                              } else {
                                _openMeetingRoom(
                                  Navigator.of(context),
                                  MeetingInfo.fromDataMap(room),
                                  onClosed: refreshActiveRoom,
                                );
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isVoice
                                        ? Icons.spatial_audio_off_rounded
                                        : Icons.video_call_rounded,
                                    size: 18,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '正在进行${isVoice ? '语音房' : '视频会议'}：$roomTitle',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: accent,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Text(
                                      '加入',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    )
                  : null,
              onTapCard: (card) {
                final uid = (card.userID ?? '').trim();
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
                  groupID: info.groupID,
                );
              },
              onTapLink: _openExternalUrl,
              onRecordCheckPermission: _checkRecordPermission,
              onRecordStart: _startRecording,
              onRecordStop: _stopRecording,
              playingVoiceMessageId: _playingVoiceId,
              onStopVoice: () => unawaited(_stopVoicePlay()),
              onTapVoice: _toggleVoicePlay,
              onTapFile: (msg) => _openExternalUrl(msg.fileElem?.sourceUrl),
              onTapVideo: (msg) => VideoPlayerPage.open(
                context,
                videoUrl: msg.videoElem?.videoUrl,
                localPath: msg.videoElem?.videoPath,
              ),
              onMoreTap: () {
                final freshInfo = _conversationCtrl.conversations
                        .where((c) => c.conversationID == info.conversationID)
                        .firstOrNull ??
                    info;
                if (info.isSingleChat) {
                  final burn = chatCtrl.privateChatState.value;
                  freshInfo.isPrivateChat = burn.enabled;
                  freshInfo.burnDuration = burn.burnDuration;
                }
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ChatSettingsPage(
                      conversation: freshInfo,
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
                      onTapSearchResult: (msg) {
                        Navigator.of(context).pop();
                        chatCtrl.requestJumpToMessage(msg);
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        )
        .then((_) {
          chatClosed = true;
          roomPollTimer?.cancel();
          unawaited(_stopVoicePlay());
          roomCardSub?.cancel();
          activeRoomNotifier?.dispose();
          chatCtrl.dispose();
          _conversationCtrl.load();
        });
  }

  Future<({MeetingInfo meeting, CallCertificate cert})> _callMeetingApi({
    required String path,
    required Map<String, dynamic> body,
  }) async {
    final base = widget.chatApiAddr.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty || widget.chatToken.isEmpty) {
      throw StateError('请使用手机号密码登录以获取 chatToken 后再发起/加入会议');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client
          .postUrl(Uri.parse('$base$path'))
          .timeout(const Duration(seconds: 10));
      req.headers.contentType = ContentType.json;
      req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
      req.headers.set('token', widget.chatToken);
      req.write(jsonEncode(body));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      final text = await resp
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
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
      final base = widget.chatApiAddr.trim().replaceAll(RegExp(r'/+$'), '');
      if (base.isEmpty || widget.chatToken.isEmpty) return;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client
          .postUrl(Uri.parse('$base/meeting/end'))
          .timeout(const Duration(seconds: 10));
      req.headers.contentType = ContentType.json;
      req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
      req.headers.set('token', widget.chatToken);
      req.write(jsonEncode({'meetingID': meetingID}));
      await req.close().timeout(const Duration(seconds: 10));
    } finally {
      client.close();
    }
    } catch (_) {}
  }

  Future<void> _refreshLiveGroupRooms() async {
    if (!mounted || widget.chatToken.isEmpty) return;
    final list = await _fetchLiveMeetings('');
    if (!mounted) return;
    final next = <String, Map<String, dynamic>>{};
    for (final room in list) {
      final gid = (room['groupID'] ?? '').toString().trim();
      if (gid.isEmpty) continue;
      next.putIfAbsent(gid, () => room);
    }
    var changed = next.length != _liveGroupRooms.length;
    if (!changed) {
      for (final entry in next.entries) {
        final prev = _liveGroupRooms[entry.key];
        if (prev == null ||
            prev['meetingID'] != entry.value['meetingID'] ||
            prev['kind'] != entry.value['kind']) {
          changed = true;
          break;
        }
      }
    }
    if (changed) {
      setState(() => _liveGroupRooms = next);
    }
  }

  Future<void> _refreshAndNotify(VoidCallback? callback) async {
    callback?.call();
    await _refreshLiveGroupRooms();
  }

  Future<List<Map<String, dynamic>>> _fetchLiveMeetings(
    String kind, {
    String? groupID,
  }) async {
    final base = widget.chatApiAddr.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty || widget.chatToken.isEmpty) {
      return const [];
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client
          .postUrl(Uri.parse('$base/meeting/list'))
          .timeout(const Duration(seconds: 10));
      req.headers.contentType = ContentType.json;
      req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
      req.headers.set('token', widget.chatToken);
      req.write(jsonEncode({
        'kind': kind,
        if (groupID != null && groupID.isNotEmpty) 'groupID': groupID,
      }));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      final text = await resp
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['errCode'] != 0) {
        return const [];
      }
      final data = json['data'];
      if (data is Map && data['meetings'] is List) {
        return (data['meetings'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return const [];
    } finally {
      client.close();
    }
  }

  static const int _largeGroupMeetingThreshold = 50;

  Future<int> _getGroupMemberCount(String groupID) async {
    try {
      final groups = await OpenIM.iMManager.groupManager.getGroupsInfo(
        groupIDList: [groupID],
      );
      if (groups.isEmpty) return 0;
      return groups.first.memberCount ?? 0;
    } catch (e) {
      debugPrint('_getGroupMemberCount failed: $e');
      return 0;
    }
  }

  Future<bool> _canManageGroupRoom(String groupID) async {
    const ownerRoleLevel = 100;
    const adminRoleLevel = 60;
    try {
      final members = await OpenIM.iMManager.groupManager.getGroupMembersInfo(
        groupID: groupID,
        userIDList: [OpenIM.iMManager.userID],
      );
      if (members.isEmpty) return false;
      final role = members.first.roleLevel ?? 0;
      return role == ownerRoleLevel || role == adminRoleLevel;
    } catch (e) {
      debugPrint('_canManageGroupRoom failed: $e');
      return false;
    }
  }

  Future<bool> _confirmReplaceGroupRoom({
    required String existingLabel,
    required String nextLabel,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Text('当前群正在进行$existingLabel'),
        content: Text('是否结束当前$existingLabel并开启新的$nextLabel？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx, true),
            child: const Text(
              '结束并开启',
              style: TextStyle(color: Color(0xFFFA5151)),
            ),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _openGroupRoomSheet({
    required String groupID,
    required String groupName,
    VoidCallback? onRoomChanged,
  }) async {
    final action = await showWeChatActionSheet<String>(
      context: context,
      items: const [
        WeChatActionSheetItem(label: '发起群语音房', value: 'voice_room'),
        WeChatActionSheetItem(label: '发起群视频会议', value: 'meeting'),
      ],
    );
    if (action == null || !mounted) return;

    final isAdmin = await _canManageGroupRoom(groupID);
    if (!mounted) return;

    if (action == 'voice_room' && !isAdmin) {
      showWeChatToast(context, '仅群主或管理员可发起语音房');
      return;
    }

    if (action == 'meeting' && !isAdmin) {
      final memberCount = await _getGroupMemberCount(groupID);
      if (!mounted) return;
      if (memberCount > _largeGroupMeetingThreshold) {
        showWeChatToast(
          context,
          '超过 $_largeGroupMeetingThreshold 人的群仅群主或管理员可发起会议',
        );
        return;
      }
    }

    final existingList = await _fetchLiveMeetings('', groupID: groupID);
    if (!mounted) return;
    var forceReplace = false;
    if (existingList.isNotEmpty) {
      final existingKind = (existingList.first['kind'] ?? 'meeting').toString();
      final existingLabel = existingKind == 'voice_room' ? '语音房' : '视频会议';
      final nextLabel = action == 'voice_room' ? '语音房' : '视频会议';
      if (!isAdmin) {
        showWeChatToast(context, '当前群正在进行$existingLabel，请直接加入');
        return;
      }
      final replace = await _confirmReplaceGroupRoom(
        existingLabel: existingLabel,
        nextLabel: nextLabel,
      );
      if (!replace || !mounted) return;
      forceReplace = true;
    }

    if (action == 'voice_room') {
      await _startGroupVoiceRoom(
        groupID: groupID,
        groupName: groupName,
        forceReplace: forceReplace,
        onRoomChanged: onRoomChanged,
      );
    } else if (action == 'meeting') {
      await _startGroupMeeting(
        groupID: groupID,
        groupName: groupName,
        forceReplace: forceReplace,
        onRoomChanged: onRoomChanged,
      );
    }
  }

  Future<void> _startGroupVoiceRoom({
    required String groupID,
    required String groupName,
    bool forceReplace = false,
    VoidCallback? onRoomChanged,
  }) async {
    final nav = Navigator.of(context);
    final roomTitle = groupName.trim().isNotEmpty ? groupName.trim() : '群语音房';

    try {
      final res = await _callMeetingApi(
        path: '/meeting/create',
        body: {
          'title': roomTitle,
          'password': '',
          'kind': 'voice_room',
          'groupID': groupID,
          if (forceReplace) 'forceReplace': true,
        },
      );
      if (!mounted) return;
      final room = VoiceRoomInfo(
        roomID: res.meeting.meetingID,
        title: res.meeting.title,
        creatorUserID: res.meeting.creatorUserID,
        groupID: res.meeting.groupID,
        startTime: res.meeting.startTime,
        status: res.meeting.status,
      );
      onRoomChanged?.call();
      unawaited(_refreshLiveGroupRooms());
      _openVoiceRoom(
        nav,
        room,
        initialCert: res.cert,
        onClosed: () => unawaited(_refreshAndNotify(onRoomChanged)),
      );
    } catch (e) {
      if (!mounted) return;
      showWeChatToast(context, '发起语音房失败: $e');
    }
  }

  Future<void> _startGroupMeeting({
    required String groupID,
    required String groupName,
    bool forceReplace = false,
    VoidCallback? onRoomChanged,
  }) async {
    final nav = Navigator.of(context);
    final meetingTitle =
        groupName.trim().isNotEmpty ? groupName.trim() : '群视频会议';

    try {
      final res = await _callMeetingApi(
        path: '/meeting/create',
        body: {
          'title': meetingTitle,
          'password': '',
          'kind': 'meeting',
          'groupID': groupID,
          if (forceReplace) 'forceReplace': true,
        },
      );
      if (!mounted) return;
      onRoomChanged?.call();
      unawaited(_refreshLiveGroupRooms());
      _openMeetingRoom(
        nav,
        res.meeting,
        initialCert: res.cert,
        onClosed: () => unawaited(_refreshAndNotify(onRoomChanged)),
      );
    } catch (e) {
      if (!mounted) return;
      showWeChatToast(context, '发起会议失败: $e');
    }
  }

  void _openMeetingFromMessage(Message msg) {
    final raw = msg.customElem?.data;
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final customType = decoded['customType'];
      final data = decoded['data'];
      if (data is! Map) return;
      final dataMap = Map<String, dynamic>.from(data);
      if (customType == MeetingInfo.customType) {
        final meeting = MeetingInfo.fromDataMap(dataMap);
        if (meeting.meetingID.isEmpty) return;
        _openMeetingRoom(Navigator.of(context), meeting);
      } else if (customType == VoiceRoomInfo.customType) {
        final room = VoiceRoomInfo.fromDataMap(dataMap);
        if (room.roomID.isEmpty) return;
        _openVoiceRoom(Navigator.of(context), room);
      }
    } catch (e) {
      debugPrint('openMeetingFromMessage failed: $e');
    }
  }

  Future<bool> _isMeetingEndedOnServer(String meetingID) async {
    final base = widget.chatApiAddr.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty || widget.chatToken.isEmpty || meetingID.isEmpty) {
      return false;
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client
          .postUrl(Uri.parse('$base/meeting/info'))
          .timeout(const Duration(seconds: 6));
      req.headers.contentType = ContentType.json;
      req.headers.set('operationID', '${DateTime.now().millisecondsSinceEpoch}');
      req.headers.set('token', widget.chatToken);
      req.write(jsonEncode({'meetingID': meetingID}));
      final resp = await req.close().timeout(const Duration(seconds: 6));
      final text = await resp
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 6));
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['errCode'] != 0) return false;
      final data = json['data'];
      return data is Map && data['status'] == 'ended';
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  void _openVoiceRoom(
    NavigatorState nav,
    VoiceRoomInfo room, {
    CallCertificate? initialCert,
    VoidCallback? onClosed,
  }) {
    if (_callCtrl.isBusy) {
      showWeChatToast(context, '当前正在通话中，请先结束通话');
      return;
    }
    final ctrl = VoiceRoomController(
      roomInfo: room,
      fetchCertificate: (roomID, userID) async {
        if (initialCert != null && initialCert.roomID == roomID) {
          return initialCert;
        }
        try {
          final res = await _callMeetingApi(
            path: '/meeting/join',
            body: {'meetingID': roomID},
          );
          return res.cert;
        } catch (e) {
          final lower = e.toString().toLowerCase();
          final needsPassword =
              lower.contains('password') || lower.contains('密码');
          if (!needsPassword || !mounted) rethrow;
          final password = await _promptMeetingPasswordDialog();
          if (password == null || password.isEmpty) {
            throw StateError('已取消输入房间密码');
          }
          final res = await _callMeetingApi(
            path: '/meeting/join',
            body: {'meetingID': roomID, 'password': password},
          );
          return res.cert;
        }
      },
      onNotice: (message) {
        if (!mounted) return;
        showWeChatToast(context, message);
      },
      onError: (e) {
        if (!mounted) return;
        if (e.toString().contains('已取消输入房间密码')) return;
        showWeChatToast(context, '加入语音房失败: $e');
      },
    );
    late final MaterialPageRoute<bool> route;
    var roomClosed = false;
    Timer? statusTimer;
    StreamSubscription<Message>? endedSub;
    void closeByRemote() {
      if (roomClosed) return;
      roomClosed = true;
      statusTimer?.cancel();
      endedSub?.cancel();
      if (mounted) {
        showWeChatToast(context, '该语音房已结束');
      }
      unawaited(ctrl.leave());
      if (route.isActive) {
        nav.removeRoute(route);
      }
    }

    route = MaterialPageRoute<bool>(
      builder: (_) => VoiceRoomPage(controller: ctrl),
    );
    endedSub = UIKitEventBridge.instance.newMessages.listen((msg) {
      final signal = MessageFormatter.parseGroupLiveSignal(msg);
      if (signal != null &&
          signal.meetingID == room.roomID &&
          signal.status == 'ended') {
        closeByRemote();
      }
    });
    statusTimer = Timer.periodic(const Duration(seconds: 60), (_) async {
      if (roomClosed || !ctrl.isConnected) return;
      final ended = await _isMeetingEndedOnServer(room.roomID);
      if (ended) closeByRemote();
    });
    final gid = room.groupID ?? '';
    if (gid.isNotEmpty) {
      unawaited(_canManageGroupRoom(gid).then((isAdmin) {
        if (!roomClosed && isAdmin) {
          ctrl.setCanEndRoom(true);
        }
      }));
    }
    nav.push<bool>(route).then((endRoom) async {
      roomClosed = true;
      statusTimer?.cancel();
      endedSub?.cancel();
      if (!_isOnLoginPage &&
          !_handlingInvalidSession &&
          endRoom == true &&
          ctrl.canEnd) {
        await _endMeetingOnServer(room.roomID);
      }
      ctrl.dispose();
      onClosed?.call();
    });
  }

  Future<String?> _promptMeetingPasswordDialog() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('输入入会密码'),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          decoration: const InputDecoration(hintText: '请输入会议密码'),
          onSubmitted: (v) => Navigator.of(dialogCtx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(null),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogCtx).pop(controller.text.trim()),
            child: const Text('加入'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  void _openMeetingRoom(
    NavigatorState nav,
    MeetingInfo meeting, {
    CallCertificate? initialCert,
    VoidCallback? onClosed,
  }) {
    if (_callCtrl.isBusy) {
      showWeChatToast(context, '当前正在通话中，请先结束通话');
      return;
    }
    final ctrl = MeetingController(
      meeting: meeting,
      fetchCertificate: (roomID, userID) async {
        if (initialCert != null && initialCert.roomID == roomID) {
          return initialCert;
        }
        try {
          final res = await _callMeetingApi(
            path: '/meeting/join',
            body: {'meetingID': roomID},
          );
          return res.cert;
        } catch (e) {
          final lower = e.toString().toLowerCase();
          final needsPassword =
              lower.contains('password') || lower.contains('密码');
          if (!needsPassword || !mounted) rethrow;
          final password = await _promptMeetingPasswordDialog();
          if (password == null || password.isEmpty) {
            throw StateError('已取消输入会议密码');
          }
          final res = await _callMeetingApi(
            path: '/meeting/join',
            body: {'meetingID': roomID, 'password': password},
          );
          return res.cert;
        }
      },
      onNotice: (message) {
        if (!mounted) return;
        showWeChatToast(context, message);
      },
      onError: (e) {
        if (!mounted) return;
        if (e.toString().contains('已取消输入会议密码')) return;
        showWeChatToast(context, '加入会议失败: $e');
      },
    );
    late final MaterialPageRoute<bool> route;
    var roomClosed = false;
    Timer? statusTimer;
    StreamSubscription<Message>? endedSub;
    void closeByRemote() {
      if (roomClosed) return;
      roomClosed = true;
      statusTimer?.cancel();
      endedSub?.cancel();
      if (mounted) {
        showWeChatToast(context, '该会议已结束');
      }
      unawaited(ctrl.leave());
      if (route.isActive) {
        nav.removeRoute(route);
      }
    }

    route = MaterialPageRoute<bool>(
      builder: (_) => MeetingRoomPage(controller: ctrl),
    );
    endedSub = UIKitEventBridge.instance.newMessages.listen((msg) {
      final signal = MessageFormatter.parseGroupLiveSignal(msg);
      if (signal != null &&
          signal.meetingID == meeting.meetingID &&
          signal.status == 'ended') {
        closeByRemote();
      }
    });
    statusTimer = Timer.periodic(const Duration(seconds: 60), (_) async {
      if (roomClosed || !ctrl.isConnected) return;
      final ended = await _isMeetingEndedOnServer(meeting.meetingID);
      if (ended) closeByRemote();
    });
    final gid = meeting.groupID ?? '';
    if (gid.isNotEmpty) {
      unawaited(_canManageGroupRoom(gid).then((isAdmin) {
        if (!roomClosed && isAdmin) {
          ctrl.setCanEndRoom(true);
        }
      }));
    }
    nav.push<bool>(route).then((endMeeting) async {
      roomClosed = true;
      statusTimer?.cancel();
      endedSub?.cancel();
      if (!_isOnLoginPage &&
          !_handlingInvalidSession &&
          endMeeting == true &&
          ctrl.canEnd) {
        await _endMeetingOnServer(meeting.meetingID);
      }
      ctrl.dispose();
      onClosed?.call();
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

  void _openUserProfile(FriendInfo friend, {String? groupID}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UserProfilePage(
          friend: friend,
          groupID: groupID,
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
    final result = await showDialog<String>(
      context: context,
      builder: (_) => const _SingleFieldDialog(
        title: '添加群聊',
        hintText: '输入群ID',
        confirmLabel: '查找',
      ),
    );
    final groupID = result ?? '';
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
    await _resetToLoginPage(reason: 'Logout');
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
            statusBannerText: _statusBannerText,
            statusBannerIsError: _statusBannerIsError,
            autoLoad: widget.pendingSession == null,
            liveGroupRooms: _liveGroupRooms.map(
              (k, v) => MapEntry(k, (v['kind'] ?? 'meeting').toString()),
            ),
            onTapLiveGroupRoom: (info, kind) {
              final gid = info.groupID ?? '';
              final room = _liveGroupRooms[gid];
              if (room == null) return;
              if (kind == 'voice_room') {
                _openVoiceRoom(
                  Navigator.of(context),
                  VoiceRoomInfo.fromDataMap(room),
                  onClosed: () => unawaited(_refreshLiveGroupRooms()),
                );
              } else {
                _openMeetingRoom(
                  Navigator.of(context),
                  MeetingInfo.fromDataMap(room),
                  onClosed: () => unawaited(_refreshLiveGroupRooms()),
                );
              }
            },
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
                    onTapMessage: (cid, msg) async {
                      final list = _conversationCtrl.conversations
                          .where((c) => c.conversationID == cid);
                      if (list.isEmpty) return;
                      final info = list.first;
                      if (!searchCtx.mounted) return;
                      Navigator.of(searchCtx).pop();
                      _openChat(info, initialJumpMessage: msg);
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
                    const _WeChatTabIcon(
                      kind: _WeChatTabIconKind.chat,
                      filled: false,
                    ),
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
                    const _WeChatTabIcon(
                      kind: _WeChatTabIconKind.chat,
                      filled: true,
                    ),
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
            BottomNavigationBarItem(
              icon: ValueListenableBuilder<int>(
                valueListenable: _contactsCtrl.friendApplicationCount,
                builder: (_, count, __) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const _WeChatTabIcon(
                      kind: _WeChatTabIconKind.contacts,
                      filled: false,
                    ),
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
                valueListenable: _contactsCtrl.friendApplicationCount,
                builder: (_, count, __) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const _WeChatTabIcon(
                      kind: _WeChatTabIconKind.contacts,
                      filled: true,
                    ),
                    if (count > 0)
                      Positioned(
                        top: -4,
                        right: -10,
                        child: UnreadBadge(count: count),
                      ),
                  ],
                ),
              ),
              label: '通讯录',
            ),
            const BottomNavigationBarItem(
              icon: _WeChatTabIcon(
                kind: _WeChatTabIconKind.me,
                filled: false,
              ),
              activeIcon: _WeChatTabIcon(
                kind: _WeChatTabIconKind.me,
                filled: true,
              ),
              label: '我',
            ),
          ],
        ),
      ),
    );
  }
}

enum _WeChatTabIconKind { chat, contacts, me }

/// WeChat-style 24x24 bottom tab bar SVG icons (outlined & solid filled).
class _WeChatTabIcon extends StatelessWidget {
  const _WeChatTabIcon({
    required this.kind,
    required this.filled,
  });

  final _WeChatTabIconKind kind;
  final bool filled;

  String get _assetPath {
    final name = switch (kind) {
      _WeChatTabIconKind.chat => 'tab_chat',
      _WeChatTabIconKind.contacts => 'tab_contacts',
      _WeChatTabIconKind.me => 'tab_me',
    };
    return 'assets/icons/${name}_${filled ? 'filled' : 'outlined'}.svg';
  }

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color ?? Colors.black87;
    return SvgPicture.asset(
      _assetPath,
      width: 24,
      height: 24,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}

class _SingleFieldDialog extends StatefulWidget {
  const _SingleFieldDialog({
    required this.title,
    required this.hintText,
    required this.confirmLabel,
  });

  final String title;
  final String hintText;
  final String confirmLabel;

  @override
  State<_SingleFieldDialog> createState() => _SingleFieldDialogState();
}

class _SingleFieldDialogState extends State<_SingleFieldDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    InputDecoration fieldDecoration(String hint) => InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: theme.secondaryTextColor, fontSize: 15),
          filled: true,
          fillColor: theme.pageBackground,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide.none,
          ),
        );

    return Dialog(
      backgroundColor: theme.surfaceColor,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: theme.primaryTextColor,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _ctrl,
                    autofocus: true,
                    style:
                        TextStyle(fontSize: 15, color: theme.primaryTextColor),
                    decoration: fieldDecoration(widget.hintText),
                  ),
                ],
              ),
            ),
            Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
            SizedBox(
              height: 52,
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => Navigator.pop(context),
                      child: Center(
                        child: Text(
                          '取消',
                          style: TextStyle(
                            fontSize: 16,
                            color: theme.primaryTextColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                  VerticalDivider(
                    width: 0.5,
                    thickness: 0.5,
                    color: theme.dividerColor,
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () => Navigator.pop(context, _ctrl.text.trim()),
                      child: Center(
                        child: Text(
                          widget.confirmLabel,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: theme.primaryColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
