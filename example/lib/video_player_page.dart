import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

/// 微信风格全屏视频播放页（优先本地文件，否则网络流式播放）。
class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({
    super.key,
    this.videoUrl,
    this.localPath,
  });

  final String? videoUrl;
  final String? localPath;

  static Future<void> open(
    BuildContext context, {
    String? videoUrl,
    String? localPath,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerPage(
          videoUrl: videoUrl,
          localPath: localPath,
        ),
      ),
    );
  }

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  VideoPlayerController? _controller;
  Object? _error;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _initController();
  }

  Future<void> _initController() async {
    final local = widget.localPath?.trim();
    final url = widget.videoUrl?.trim();
    final hasLocal =
        local != null && local.isNotEmpty && File(local).existsSync();
    final hasUrl = url != null && url.isNotEmpty;

    if (!hasLocal && !hasUrl) {
      if (!mounted) return;
      setState(() => _error = StateError('no video source'));
      return;
    }

    if (hasLocal) {
      final ok = await _tryStart(
        VideoPlayerController.file(File(local)),
        reportError: !hasUrl,
      );
      if (ok) return;
    }
    if (hasUrl && mounted) {
      await _tryStart(
        VideoPlayerController.networkUrl(Uri.parse(url)),
        reportError: true,
      );
    }
  }

  Future<bool> _tryStart(
    VideoPlayerController ctrl, {
    required bool reportError,
  }) async {
    try {
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return false;
      }
      _controller?.removeListener(_onPlayerUpdate);
      await _controller?.dispose();
      _controller = ctrl;
      ctrl.addListener(_onPlayerUpdate);
      await ctrl.setLooping(true);
      await ctrl.play();
      setState(() {
        _error = null;
        _initialized = true;
      });
      return true;
    } catch (e) {
      await ctrl.dispose();
      if (mounted && reportError) {
        setState(() => _error = e);
      }
      return false;
    }
  }

  void _onPlayerUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _controller?.removeListener(_onPlayerUpdate);
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlay() {
    final ctrl = _controller;
    if (ctrl == null || !_initialized) return;
    if (ctrl.value.isPlaying) {
      ctrl.pause();
    } else {
      ctrl.play();
    }
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final isPlaying = ctrl?.value.isPlaying ?? false;
    final isBuffering = ctrl?.value.isBuffering ?? false;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _togglePlay,
            child: Center(
              child: _error != null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          color: Colors.white54,
                          size: 48,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '视频加载失败：$_error',
                          style: const TextStyle(color: Colors.white70),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : !_initialized || ctrl == null
                      ? const CircularProgressIndicator(color: Colors.white)
                      : AspectRatio(
                          aspectRatio: ctrl.value.aspectRatio == 0
                              ? 9 / 16
                              : ctrl.value.aspectRatio,
                          child: VideoPlayer(ctrl),
                        ),
            ),
          ),
          if (_initialized && !isPlaying && _error == null)
            IgnorePointer(
              child: Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(
                    color: Color(0x73000000),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 42,
                  ),
                ),
              ),
            ),
          if (_initialized && isBuffering)
            const IgnorePointer(
              child: Center(
                child: CircularProgressIndicator(color: Colors.white70),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0x99000000), Colors.transparent],
                  ),
                ),
                child: Row(
                  children: [
                    Material(
                      color: const Color(0x73000000),
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: IconButton(
                        tooltip: '关闭',
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (_initialized && ctrl != null) ...[
                      Text(
                        _formatDuration(ctrl.value.position),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: VideoProgressIndicator(
                          ctrl,
                          allowScrubbing: true,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          colors: const VideoProgressColors(
                            playedColor: Color(0xFF07C160),
                            bufferedColor: Colors.white38,
                            backgroundColor: Colors.white24,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _formatDuration(ctrl.value.duration),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
