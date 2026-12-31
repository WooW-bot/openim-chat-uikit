import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';
import 'package:video_player/video_player.dart' hide VideoTrack;

class _LiveComment {
  const _LiveComment({
    required this.userID,
    required this.nickname,
    required this.content,
    required this.timestamp,
  });

  final String userID;
  final String nickname;
  final String content;
  final int timestamp;
}

class _DanmakuEntry {
  const _DanmakuEntry({
    required this.id,
    required this.text,
    required this.lane,
  });

  final int id;
  final String text;
  final int lane;
}

class _FloatingHeart {
  const _FloatingHeart({
    required this.id,
    required this.drift,
    required this.color,
  });

  final int id;
  final double drift;
  final Color color;
}

/// Immersive Douyin / WeChat Channels-style live stream viewer (`kind == 'live_course'`).
///
/// Features:
/// - Full-screen video canvas with top floating live status bar
/// - Bottom-left translucent scrolling comment feed with top fade mask
/// - Floating danmaku overlay (toggleable)
/// - Bottom floating input bar, mute, fullscreen landscape toggle, and like hearts
/// - Room-scoped SSE real-time `ended` detection and live viewer count sync
class LiveCoursePlayerPage extends StatefulWidget {
  const LiveCoursePlayerPage({
    super.key,
    required this.title,
    required this.roomID,
    required this.playUrl,
    required this.viewerCount,
    this.creatorUserID = '',
    this.canEnd = false,
    this.liveURL,
    this.liveToken,
    this.eventsUrl,
    this.authToken,
    this.onSendComment,
    this.onLeave,
    this.onEnd,
  });

  final String title;
  final String roomID;
  final String playUrl;
  final int viewerCount;
  final String creatorUserID;
  final bool canEnd;
  final String? liveURL;
  final String? liveToken;
  final String? eventsUrl;
  final String? authToken;
  final Future<void> Function(String content)? onSendComment;
  final Future<void> Function()? onLeave;
  final Future<void> Function()? onEnd;

  @override
  State<LiveCoursePlayerPage> createState() => _LiveCoursePlayerPageState();
}

class _LiveCoursePlayerPageState extends State<LiveCoursePlayerPage> {
  static const int _maxComments = 200;
  static const int _danmakuLanes = 4;
  static const List<Color> _heartColors = [
    Color(0xFFFA5151),
    Color(0xFFFF7A9E),
    Color(0xFFFFB74D),
    Color(0xFFFF5252),
  ];

  VideoPlayerController? _player;
  Room? _rtcRoom;
  EventsListener<RoomEvent>? _rtcListener;
  VideoTrack? _rtcVideoTrack;
  bool _isFrontCamera = true;
  bool _micEnabled = true;

  bool _loading = true;
  String? _error;
  bool _exiting = false;
  late int _viewerCount;
  int _lastVersion = 0;
  HttpClient? _sseClient;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;

  bool _isFullscreen = false;
  bool _muted = false;
  bool _danmakuEnabled = false;
  bool _sending = false;
  int _nextDanmakuId = 0;
  int _nextHeartId = 0;

  bool get _isRtcMode =>
      widget.playUrl.trim().isEmpty &&
      (widget.liveURL?.trim().isNotEmpty ?? false) &&
      (widget.liveToken?.trim().isNotEmpty ?? false);

  final math.Random _rng = math.Random();
  final List<_LiveComment> _comments = <_LiveComment>[];
  final List<_DanmakuEntry> _danmakus = <_DanmakuEntry>[];
  final List<_FloatingHeart> _hearts = <_FloatingHeart>[];
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _viewerCount = widget.viewerCount;
    if (_isRtcMode) {
      _initRtc();
    } else {
      _initPlayer();
    }
    _connectEvents();
  }

  Future<void> _initRtc() async {
    final liveURL = widget.liveURL!.trim();
    final liveToken = widget.liveToken!.trim();
    final room = Room(
      roomOptions: const RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultCameraCaptureOptions: CameraCaptureOptions(
          cameraPosition: CameraPosition.front,
        ),
      ),
    );
    _rtcRoom = room;
    final listener = room.createListener();
    _rtcListener = listener;
    listener
      ..on<LocalTrackPublishedEvent>((_) => _refreshRtcTrack())
      ..on<LocalTrackUnpublishedEvent>((_) => _refreshRtcTrack())
      ..on<TrackSubscribedEvent>((_) => _refreshRtcTrack())
      ..on<TrackUnsubscribedEvent>((_) => _refreshRtcTrack())
      ..on<ParticipantConnectedEvent>((_) => _refreshRtcTrack())
      ..on<ParticipantDisconnectedEvent>((_) => _refreshRtcTrack())
      ..on<RoomDisconnectedEvent>((_) {
        if (!_exiting && mounted) {
          setState(() {
            _rtcVideoTrack = null;
            _loading = false;
          });
        }
      });

    try {
      await room.connect(liveURL, liveToken);
      if (!mounted || _exiting) {
        await room.disconnect();
        return;
      }
      if (widget.canEnd) {
        try {
          await room.localParticipant?.setCameraEnabled(true);
        } catch (e) {
          debugPrint('[LiveCourseRTC] camera unavailable: $e');
        }
        try {
          await room.localParticipant?.setMicrophoneEnabled(true);
        } catch (e) {
          debugPrint('[LiveCourseRTC] mic unavailable: $e');
        }
      }
      _refreshRtcTrack();
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('[LiveCourseRTC] connect failed: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '连接直播间失败，请检查网络';
      });
    }
  }

  void _refreshRtcTrack() {
    final room = _rtcRoom;
    if (room == null || !mounted) return;
    VideoTrack? picked;
    if (widget.canEnd) {
      for (final pub in room.localParticipant?.videoTrackPublications ?? const []) {
        if (pub.track is VideoTrack) {
          picked = pub.track as VideoTrack;
          break;
        }
      }
    } else {
      final remotes = room.remoteParticipants.values;
      for (final p in remotes) {
        if (widget.creatorUserID.isNotEmpty &&
            p.identity != widget.creatorUserID) {
          continue;
        }
        for (final pub in p.videoTrackPublications) {
          if (pub.track is VideoTrack) {
            picked = pub.track as VideoTrack;
            break;
          }
        }
        if (picked != null) break;
      }
      if (picked == null) {
        for (final p in remotes) {
          for (final pub in p.videoTrackPublications) {
            if (pub.track is VideoTrack) {
              picked = pub.track as VideoTrack;
              break;
            }
          }
          if (picked != null) break;
        }
      }
    }
    if (picked != _rtcVideoTrack) {
      setState(() => _rtcVideoTrack = picked);
    }
  }

  Future<void> _switchCamera() async {
    final local = _rtcRoom?.localParticipant;
    if (local == null) return;
    final nextFront = !_isFrontCamera;
    try {
      for (final pub in local.videoTrackPublications) {
        final track = pub.track;
        if (track is LocalVideoTrack) {
          await track.setCameraPosition(
            nextFront ? CameraPosition.front : CameraPosition.back,
          );
        }
      }
      if (mounted) setState(() => _isFrontCamera = nextFront);
    } catch (e) {
      debugPrint('[LiveCourseRTC] switch camera failed: $e');
    }
  }

  Future<void> _toggleMic() async {
    final local = _rtcRoom?.localParticipant;
    if (local == null) return;
    final next = !_micEnabled;
    try {
      await local.setMicrophoneEnabled(next);
      if (mounted) setState(() => _micEnabled = next);
    } catch (e) {
      debugPrint('[LiveCourseRTC] toggle mic failed: $e');
    }
  }

  Future<void> _disposeRtc() async {
    final listener = _rtcListener;
    final room = _rtcRoom;
    _rtcListener = null;
    _rtcRoom = null;
    _rtcVideoTrack = null;
    await listener?.dispose();
    try {
      await room?.disconnect();
    } catch (_) {}
    await room?.dispose();
  }

  void _connectEvents() {
    final url = widget.eventsUrl?.trim() ?? '';
    final token = widget.authToken?.trim() ?? '';
    if (url.isEmpty || token.isEmpty || _exiting || !mounted) return;
    _sseClient?.close(force: true);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    _sseClient = client;
    unawaited(_listenEvents(client, url, token));
  }

  Future<void> _listenEvents(HttpClient client, String url, String token) async {
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('Accept', 'text/event-stream');
      req.headers.set('Cache-Control', 'no-cache');
      req.headers.set(
        'operationID',
        '${DateTime.now().millisecondsSinceEpoch}',
      );
      req.headers.set('token', token);
      final resp = await req.close();
      final mime = resp.headers.contentType?.mimeType ?? '';
      if (resp.statusCode != 200 || mime != 'text/event-stream') {
        debugPrint(
          '[LiveCourseSSE] unexpected response status=${resp.statusCode} mime=$mime',
        );
        _scheduleReconnect();
        return;
      }
      _reconnectAttempts = 0;
      var currentEvent = 'state';
      await for (final line
          in resp.transform(utf8.decoder).transform(const LineSplitter())) {
        if (!mounted || _exiting) return;
        if (line.startsWith('event:')) {
          currentEvent = line.substring(6).trim();
          continue;
        }
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty) continue;
        final decoded = jsonDecode(payload);
        if (decoded is! Map) continue;
        final version = (decoded['version'] as num?)?.toInt() ?? 0;
        if (version > 0 && version <= _lastVersion) continue;
        if (version > 0) _lastVersion = version;

        final reason = (decoded['reason'] ?? '').toString();
        if (currentEvent == 'comment' || reason == 'comment') {
          final content = (decoded['content'] ?? '').toString().trim();
          if (content.isNotEmpty) {
            _appendComment(
              _LiveComment(
                userID: (decoded['userID'] ?? '').toString(),
                nickname: (decoded['nickname'] ?? '观众').toString(),
                content: content,
                timestamp: (decoded['timestamp'] as num?)?.toInt() ??
                    DateTime.now().millisecondsSinceEpoch,
              ),
            );
          }
          continue;
        }

        final status = (decoded['status'] ?? '').toString();
        final count = (decoded['participantCount'] as num?)?.toInt();
        if (count != null && count != _viewerCount && mounted) {
          setState(() => _viewerCount = count);
        }
        if (status == 'ended') {
          _handleRemoteEnded();
          return;
        }
      }
      _scheduleReconnect();
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (!mounted || _exiting) return;
    _reconnectTimer?.cancel();
    final delaySec = (_reconnectAttempts < 3) ? (1 << _reconnectAttempts) : 5;
    _reconnectAttempts++;
    _reconnectTimer = Timer(Duration(seconds: delaySec), _connectEvents);
  }

  void _handleRemoteEnded() {
    if (_exiting || !mounted) return;
    _exiting = true;
    _reconnectTimer?.cancel();
    _sseClient?.close(force: true);
    if (_isFullscreen) {
      _isFullscreen = false;
      _restorePortrait();
    }
    _player?.setVolume(0);
    unawaited(_disposePlayer());
    unawaited(_disposeRtc());
    showWeChatToast(context, '主播已下播');
    Navigator.of(context).pop();
  }

  Future<void> _disposePlayer() async {
    final ctrl = _player;
    _player = null;
    if (ctrl == null) return;
    try {
      await ctrl.setVolume(0);
    } catch (_) {}
    try {
      await ctrl.pause();
    } catch (_) {}
    try {
      await ctrl.dispose();
    } catch (_) {}
  }

  Future<void> _initPlayer() async {
    final url = widget.playUrl.trim();
    if (url.isEmpty) {
      setState(() {
        _loading = false;
        _error = '暂未配置直播流地址（HLS/FLV）';
      });
      return;
    }
    final ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
    _player = ctrl;
    try {
      await ctrl.initialize();
      if (!mounted || _exiting || _player != ctrl) {
        try {
          await ctrl.setVolume(0);
          await ctrl.pause();
          await ctrl.dispose();
        } catch (_) {}
        return;
      }
      await ctrl.play();
      if (!mounted || _exiting || _player != ctrl) {
        try {
          await ctrl.setVolume(0);
          await ctrl.pause();
          await ctrl.dispose();
        } catch (_) {}
        return;
      }
      setState(() {
        _loading = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('[LiveCoursePlayer] load failed: $e');
      if (_player == ctrl) {
        _player = null;
      }
      try {
        await ctrl.dispose();
      } catch (_) {}
      if (!mounted || _exiting) return;
      setState(() {
        _loading = false;
        _error = '直播流加载失败，请检查流地址或网络';
      });
    }
  }

  void _appendComment(_LiveComment comment) {
    if (!mounted) return;
    setState(() {
      _comments.add(comment);
      if (_comments.length > _maxComments) {
        _comments.removeAt(0);
      }
      if (_danmakuEnabled) {
        final id = _nextDanmakuId++;
        _danmakus.add(
          _DanmakuEntry(
            id: id,
            text: comment.content,
            lane: id % _danmakuLanes,
          ),
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _removeDanmaku(int id) {
    if (!mounted) return;
    setState(() => _danmakus.removeWhere((d) => d.id == id));
  }

  void _spawnHeart() {
    if (!mounted) return;
    HapticFeedback.lightImpact();
    final id = _nextHeartId++;
    final drift = (_rng.nextDouble() - 0.5) * 44;
    final color = _heartColors[_rng.nextInt(_heartColors.length)];
    setState(() {
      _hearts.add(_FloatingHeart(id: id, drift: drift, color: color));
    });
  }

  void _removeHeart(int id) {
    if (!mounted) return;
    setState(() => _hearts.removeWhere((h) => h.id == id));
  }

  Future<void> _sendComment() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _sending || widget.onSendComment == null) return;
    setState(() => _sending = true);
    try {
      await widget.onSendComment!(text);
      if (!mounted) return;
      _inputCtrl.clear();
    } catch (e) {
      if (!mounted) return;
      showWeChatToast(context, e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _restorePortrait() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const []);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isFullscreen) {
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
        ]);
      }
    });
  }

  void _toggleFullscreen() {
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    if (next) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      _restorePortrait();
    }
  }

  void _toggleMute() {
    final next = !_muted;
    if (_isRtcMode) {
      final room = _rtcRoom;
      if (room != null) {
        for (final p in room.remoteParticipants.values) {
          for (final pub in p.audioTrackPublications) {
            if (next) {
              unawaited(pub.unsubscribe());
            } else {
              unawaited(pub.subscribe());
            }
          }
        }
      }
      setState(() => _muted = next);
      return;
    }
    final player = _player;
    if (player == null) return;
    player.setVolume(next ? 0 : 1);
    setState(() => _muted = next);
  }

  @override
  void dispose() {
    _exiting = true;
    _reconnectTimer?.cancel();
    _sseClient?.close(force: true);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    if (_isFullscreen) {
      _restorePortrait();
    }
    unawaited(_disposeRtc());
    unawaited(_disposePlayer());
    super.dispose();
  }

  Future<void> _handleExit({bool endCourse = false}) async {
    if (_exiting) return;
    if (!endCourse && _isFullscreen) {
      _toggleFullscreen();
      return;
    }
    _exiting = true;
    _reconnectTimer?.cancel();
    _sseClient?.close(force: true);
    if (_isFullscreen) {
      _isFullscreen = false;
      _restorePortrait();
    }
    await _disposePlayer();
    await _disposeRtc();
    if (endCourse && widget.canEnd && widget.onEnd != null) {
      await widget.onEnd!();
    } else if (widget.onLeave != null) {
      await widget.onLeave!();
    }
    if (mounted) Navigator.of(context).pop();
  }

  Widget _roundAction({
    required IconData icon,
    required VoidCallback onTap,
    Color color = Colors.white,
    String? tooltip,
  }) {
    final btn = GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: color, size: 20),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip, child: btn) : btn;
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final media = MediaQuery.of(context);
    final isLandscape = _isFullscreen || media.orientation == Orientation.landscape;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleExit();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: true,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Video layer (full-bleed black canvas, centered aspect)
              if (_loading)
                const Center(
                  child: CupertinoActivityIndicator(
                    color: Colors.white,
                    radius: 14,
                  ),
                )
              else if (_error != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.live_tv_rounded,
                          color: Colors.white54,
                          size: 44,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                          ),
                        ),
                        if (_isRtcMode || widget.playUrl.trim().isNotEmpty) ...[
                          const SizedBox(height: 10),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _loading = true;
                                _error = null;
                              });
                              if (_isRtcMode) {
                                unawaited(_disposeRtc().then((_) => _initRtc()));
                              } else {
                                unawaited(_disposePlayer().then((_) {
                                  if (mounted && !_exiting) _initPlayer();
                                }));
                              }
                            },
                            child: const Text(
                              '重新加载',
                              style: TextStyle(
                                color: Color(0xFF07C160),
                                fontSize: 14.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else if (_isRtcMode)
                _rtcVideoTrack != null
                    ? VideoTrackRenderer(
                        _rtcVideoTrack!,
                        fit: VideoViewFit.cover,
                        mirrorMode: widget.canEnd && _isFrontCamera
                            ? VideoViewMirrorMode.mirror
                            : VideoViewMirrorMode.off,
                      )
                    : Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.videocam_off_outlined,
                              color: Colors.white54,
                              size: 44,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              widget.canEnd
                                  ? '摄像头未开启或不可用'
                                  : '等待主播开启画面...',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      )
              else if (player != null && player.value.isInitialized)
                Align(
                  alignment: isLandscape
                      ? Alignment.center
                      : const Alignment(0, -0.22),
                  child: AspectRatio(
                    aspectRatio: player.value.aspectRatio > 0
                        ? player.value.aspectRatio
                        : (16 / 9),
                    child: VideoPlayer(player),
                  ),
                ),

              // 2. Subtle top & bottom gradient scrims for readability
              IgnorePointer(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    height: 110,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black54, Colors.transparent],
                      ),
                    ),
                  ),
                ),
              ),
              IgnorePointer(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    height: isLandscape ? 140 : 280,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                  ),
                ),
              ),

              // 3. Floating danmaku layer
              if (_danmakuEnabled && _danmakus.isNotEmpty)
                Positioned(
                  top: media.padding.top + 58,
                  left: 0,
                  right: 0,
                  height: 120,
                  child: IgnorePointer(
                    child: _DanmakuOverlay(
                      entries: _danmakus,
                      onFinished: _removeDanmaku,
                    ),
                  ),
                ),

              // 4. Floating hearts layer (bottom-right)
              if (_hearts.isNotEmpty)
                Positioned(
                  right: 16,
                  bottom: media.padding.bottom + 56,
                  width: 80,
                  height: 220,
                  child: IgnorePointer(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final h in _hearts)
                          _FloatingHeartBubble(
                            key: ValueKey(h.id),
                            heart: h,
                            onFinished: _removeHeart,
                          ),
                      ],
                    ),
                  ),
                ),

              // 5. Top floating status bar
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 28,
                                    height: 28,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFFA5151),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.live_tv_rounded,
                                      color: Colors.white,
                                      size: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          widget.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            height: 1.15,
                                          ),
                                        ),
                                        Text(
                                          '$_viewerCount 人在看 · ${widget.roomID}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11,
                                            height: 1.2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (widget.canEnd) ...[
                          GestureDetector(
                            onTap: () => _handleExit(endCourse: true),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFA5151),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: const Text(
                                '下播',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        _roundAction(
                          icon: Icons.close_rounded,
                          onTap: () => _handleExit(),
                          tooltip: _isFullscreen ? '退出全屏' : '离开直播间',
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 6. Bottom-left translucent scrolling comment feed + bottom input bar
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_comments.isNotEmpty)
                        Container(
                          constraints: BoxConstraints(
                            maxHeight: isLandscape ? 120 : 210,
                            maxWidth: media.size.width * (isLandscape ? 0.5 : 0.78),
                          ),
                          margin: const EdgeInsets.only(left: 12, bottom: 8),
                          child: ShaderMask(
                            shaderCallback: (rect) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.white,
                                Colors.white,
                              ],
                              stops: [0.0, 0.22, 1.0],
                            ).createShader(rect),
                            blendMode: BlendMode.dstIn,
                            child: ListView.builder(
                              controller: _scrollCtrl,
                              shrinkWrap: true,
                              padding: const EdgeInsets.only(top: 12),
                              itemCount: _comments.length,
                              itemBuilder: (_, i) {
                                final c = _comments[i];
                                final isHost =
                                    widget.creatorUserID.isNotEmpty &&
                                        c.userID == widget.creatorUserID;
                                return Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.black.withValues(alpha: 0.38),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: RichText(
                                      text: TextSpan(
                                        style: const TextStyle(
                                          fontSize: 13,
                                          height: 1.3,
                                          color: Colors.white,
                                        ),
                                        children: [
                                          if (isHost)
                                            WidgetSpan(
                                              alignment:
                                                  PlaceholderAlignment.middle,
                                              child: Container(
                                                margin: const EdgeInsets.only(
                                                  right: 4,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 1,
                                                ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFFFA5151),
                                                  borderRadius:
                                                      BorderRadius.circular(3),
                                                ),
                                                child: const Text(
                                                  '主播',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          TextSpan(
                                            text: '${c.nickname}：',
                                            style: TextStyle(
                                              color: isHost
                                                  ? const Color(0xFFFFE082)
                                                  : const Color(0xFF80D8FF),
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          TextSpan(text: c.content),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                height: 36,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: TextField(
                                  controller: _inputCtrl,
                                  enabled: widget.onSendComment != null &&
                                      !_sending,
                                  maxLength: 200,
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: (_) => _sendComment(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                  ),
                                  decoration: const InputDecoration(
                                    hintText: '说点什么...',
                                    hintStyle: TextStyle(
                                      color: Colors.white60,
                                      fontSize: 13.5,
                                    ),
                                    counterText: '',
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 9,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _roundAction(
                              icon: _danmakuEnabled
                                  ? Icons.subtitles_rounded
                                  : Icons.subtitles_off_rounded,
                              color: _danmakuEnabled
                                  ? Colors.white
                                  : Colors.white54,
                              onTap: () {
                                setState(() {
                                  _danmakuEnabled = !_danmakuEnabled;
                                  if (!_danmakuEnabled) _danmakus.clear();
                                });
                              },
                              tooltip: _danmakuEnabled ? '关闭弹幕' : '开启弹幕',
                            ),
                            const SizedBox(width: 8),
                            if (_isRtcMode && widget.canEnd) ...[
                              _roundAction(
                                icon: _micEnabled
                                    ? Icons.mic_rounded
                                    : Icons.mic_off_rounded,
                                color: _micEnabled
                                    ? Colors.white
                                    : const Color(0xFFFA5151),
                                onTap: _toggleMic,
                                tooltip: _micEnabled ? '静音麦克风' : '开启麦克风',
                              ),
                              const SizedBox(width: 8),
                              _roundAction(
                                icon: Icons.cameraswitch_rounded,
                                onTap: _switchCamera,
                                tooltip: '翻转摄像头',
                              ),
                            ] else ...[
                              _roundAction(
                                icon: _muted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                onTap: _toggleMute,
                                tooltip: _muted ? '取消静音' : '静音',
                              ),
                              const SizedBox(width: 8),
                              _roundAction(
                                icon: _isFullscreen
                                    ? Icons.fullscreen_exit_rounded
                                    : Icons.fullscreen_rounded,
                                onTap: _toggleFullscreen,
                                tooltip: _isFullscreen ? '退出全屏' : '横屏全屏',
                              ),
                            ],
                            const SizedBox(width: 8),
                            _roundAction(
                              icon: Icons.favorite_rounded,
                              color: const Color(0xFFFA5151),
                              onTap: _spawnHeart,
                              tooltip: '点赞',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DanmakuOverlay extends StatelessWidget {
  const _DanmakuOverlay({
    required this.entries,
    required this.onFinished,
  });

  final List<_DanmakuEntry> entries;
  final void Function(int id) onFinished;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (final entry in entries)
              _DanmakuBubble(
                key: ValueKey(entry.id),
                entry: entry,
                maxWidth: constraints.maxWidth,
                onFinished: onFinished,
              ),
          ],
        );
      },
    );
  }
}

class _DanmakuBubble extends StatefulWidget {
  const _DanmakuBubble({
    super.key,
    required this.entry,
    required this.maxWidth,
    required this.onFinished,
  });

  final _DanmakuEntry entry;
  final double maxWidth;
  final void Function(int id) onFinished;

  @override
  State<_DanmakuBubble> createState() => _DanmakuBubbleState();
}

class _DanmakuBubbleState extends State<_DanmakuBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5500),
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onFinished(widget.entry.id);
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = 6.0 + widget.entry.lane * 26.0;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) {
        final totalDistance = widget.maxWidth + 280;
        final dx = widget.maxWidth - (_ctrl.value * totalDistance);
        return Positioned(
          top: top,
          left: dx,
          child: child!,
        );
      },
      child: Text(
        widget.entry.text,
        maxLines: 1,
        softWrap: false,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          shadows: [
            Shadow(color: Colors.black87, blurRadius: 3, offset: Offset(0, 1)),
          ],
        ),
      ),
    );
  }
}

class _FloatingHeartBubble extends StatefulWidget {
  const _FloatingHeartBubble({
    super.key,
    required this.heart,
    required this.onFinished,
  });

  final _FloatingHeart heart;
  final void Function(int id) onFinished;

  @override
  State<_FloatingHeartBubble> createState() => _FloatingHeartBubbleState();
}

class _FloatingHeartBubbleState extends State<_FloatingHeartBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onFinished(widget.heart.id);
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final t = _ctrl.value;
        final bottom = t * 180;
        final sway = math.sin(t * math.pi * 2) * 10 + widget.heart.drift * t;
        final opacity = (1.0 - t).clamp(0.0, 1.0);
        final scale = t < 0.15 ? 0.6 + (t / 0.15) * 0.5 : 1.1 - t * 0.25;
        return Positioned(
          bottom: bottom,
          right: 16 + sway,
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(
              scale: scale,
              child: Icon(
                Icons.favorite_rounded,
                color: widget.heart.color,
                size: 26,
              ),
            ),
          ),
        );
      },
    );
  }
}
