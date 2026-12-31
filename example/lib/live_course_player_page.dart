import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';
import 'package:video_player/video_player.dart';

/// One-way large live course viewer (`kind == 'live_course'`).
///
/// Streams HLS/FLV via `playUrl` using `video_player` with an adaptive
/// WeChat-style info bar below. Does not use LiveKit RTC so it scales to
/// unlimited viewers when backed by a CDN stream.
class LiveCoursePlayerPage extends StatefulWidget {
  const LiveCoursePlayerPage({
    super.key,
    required this.title,
    required this.roomID,
    required this.playUrl,
    required this.viewerCount,
    this.canEnd = false,
    this.onLeave,
    this.onEnd,
  });

  final String title;
  final String roomID;
  final String playUrl;
  final int viewerCount;
  final bool canEnd;
  final Future<void> Function()? onLeave;
  final Future<void> Function()? onEnd;

  @override
  State<LiveCoursePlayerPage> createState() => _LiveCoursePlayerPageState();
}

class _LiveCoursePlayerPageState extends State<LiveCoursePlayerPage> {
  VideoPlayerController? _player;
  bool _loading = true;
  String? _error;
  bool _exiting = false;

  @override
  void initState() {
    super.initState();
    _initPlayer();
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
    try {
      final ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
      _player = ctrl;
      await ctrl.initialize();
      await ctrl.play();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '直播流加载失败：$e';
      });
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _handleExit({bool endCourse = false}) async {
    if (_exiting) return;
    _exiting = true;
    if (endCourse && widget.canEnd && widget.onEnd != null) {
      await widget.onEnd!();
    } else if (widget.onLeave != null) {
      await widget.onLeave!();
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final player = _player;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleExit();
      },
      child: Scaffold(
        backgroundColor: theme.pageBackground,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          elevation: 0,
          title: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          actions: [
            if (widget.canEnd)
              TextButton(
                onPressed: () => _handleExit(endCourse: true),
                child: const Text(
                  '下播',
                  style: TextStyle(
                    color: Color(0xFFFA5151),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        body: Column(
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ColoredBox(
                color: Colors.black,
                child: _loading
                    ? const Center(
                        child: CupertinoActivityIndicator(color: Colors.white),
                      )
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.live_tv_rounded,
                                    color: Colors.white54,
                                    size: 40,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  if (widget.playUrl.trim().isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    TextButton(
                                      onPressed: () {
                                        setState(() {
                                          _loading = true;
                                          _error = null;
                                        });
                                        _player?.dispose();
                                        _player = null;
                                        _initPlayer();
                                      },
                                      child: const Text(
                                        '重新加载',
                                        style: TextStyle(
                                          color: Color(0xFF07C160),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          )
                        : (player != null && player.value.isInitialized
                            ? VideoPlayer(player)
                            : const SizedBox.shrink()),
              ),
            ),
            Container(
              width: double.infinity,
              color: theme.surfaceColor,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFA5151).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      '直播中',
                      style: TextStyle(
                        color: Color(0xFFFA5151),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '直播号 ${widget.roomID} · ${widget.viewerCount} 人在看',
                      style: TextStyle(
                        color: theme.secondaryTextColor,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: Text(
                  '大班课为单向直播观看模式（不限人数）',
                  style: TextStyle(
                    color: theme.hintTextColor,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
