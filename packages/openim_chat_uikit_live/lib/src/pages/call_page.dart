import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

import '../controllers/call_controller.dart';
import '../models/call_models.dart';

/// Full-screen WeChat-style 1v1 audio/video call page driven by [CallController].
class CallPage extends StatefulWidget {
  const CallPage({
    super.key,
    required this.controller,
    this.onMinimize,
  });

  final CallController controller;
  /// Optional handler to collapse the full-screen call page into a floating
  /// mini window managed by the host app.
  final VoidCallback? onMinimize;

  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onChanged());
  }

  void _onChanged() {
    if (!mounted || _popped) return;
    if (widget.controller.state == CallState.ended ||
        widget.controller.state == CallState.idle) {
      _popped = true;
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            widget.controller.hangup();
          }
        },
        child: Scaffold(
          backgroundColor: const Color(0xFF1A1A1A),
          body: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final c = widget.controller;
              final isVideo = c.callType == CallType.video;
              final statusText = switch (c.state) {
                CallState.calling => '正在等待对方接受邀请...',
                CallState.incoming =>
                  isVideo ? '邀请你视频通话' : '邀请你语音通话',
                CallState.connecting => '连接中...',
                CallState.connected => c.formattedDuration,
                _ => '',
              };

              return Stack(
                fit: StackFit.expand,
                children: [
                  if (isVideo && c.remoteVideoTrack != null)
                    VideoTrackRenderer(
                      c.remoteVideoTrack!,
                      fit: VideoViewFit.cover,
                    )
                  else if (isVideo &&
                      c.localVideoTrack != null &&
                      c.state != CallState.connected)
                    VideoTrackRenderer(
                      c.localVideoTrack!,
                      fit: VideoViewFit.cover,
                    )
                  else
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFF2B2E34), Color(0xFF15171A)],
                        ),
                      ),
                    ),
                  if (isVideo &&
                      c.state == CallState.connected &&
                      c.localVideoTrack != null &&
                      c.cameraEnabled)
                    Positioned(
                      top: MediaQuery.paddingOf(context).top + 56,
                      right: 16,
                      width: 96,
                      height: 140,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: VideoTrackRenderer(
                          c.localVideoTrack!,
                          fit: VideoViewFit.cover,
                        ),
                      ),
                    ),
                SafeArea(
                  child: Column(
                    children: [
                      if (widget.onMinimize != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: IconButton(
                            onPressed: widget.onMinimize,
                            icon: const Icon(
                              Icons.picture_in_picture_alt_outlined,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      SizedBox(height: widget.onMinimize != null ? 16 : 64),
                      if (!isVideo || c.remoteVideoTrack == null) ...[
                        WeChatAvatar(
                          url: c.peerAvatar,
                          name: c.peerName,
                          size: 96,
                          radius: 12,
                        ),
                        const SizedBox(height: 20),
                        Text(
                          c.peerName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        statusText,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 15,
                        ),
                      ),
                      const Spacer(),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 48),
                        child: _buildControls(c, isVideo),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
      ),
    );
  }

  Widget _buildControls(CallController c, bool isVideo) {
    if (c.state == CallState.incoming) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _CircleAction(
            icon: Icons.call_end_rounded,
            label: '拒绝',
            backgroundColor: const Color(0xFFFA5151),
            onTap: c.reject,
          ),
          _CircleAction(
            icon: isVideo ? Icons.videocam_rounded : Icons.call_rounded,
            label: '接听',
            backgroundColor: const Color(0xFF07C160),
            onTap: c.accept,
          ),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _CircleAction(
          icon: c.micEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
          label: c.micEnabled ? '麦克风已开' : '已静音',
          backgroundColor: c.micEnabled ? Colors.white24 : Colors.white,
          iconColor: c.micEnabled ? Colors.white : Colors.black87,
          onTap: c.toggleMic,
        ),
        _CircleAction(
          icon: Icons.call_end_rounded,
          label: c.state == CallState.calling ? '取消' : '挂断',
          backgroundColor: const Color(0xFFFA5151),
          onTap: c.hangup,
        ),
        if (isVideo)
          _CircleAction(
            icon: c.cameraEnabled
                ? Icons.cameraswitch_rounded
                : Icons.videocam_off_rounded,
            label: c.cameraEnabled ? '翻转' : '摄像头已关',
            backgroundColor: Colors.white24,
            onTap: c.cameraEnabled ? c.switchCamera : c.toggleCamera,
          )
        else
          _CircleAction(
            icon: c.speakerEnabled
                ? Icons.volume_up_rounded
                : Icons.volume_down_rounded,
            label: c.speakerEnabled ? '免提已开' : '听筒',
            backgroundColor: c.speakerEnabled ? Colors.white : Colors.white24,
            iconColor: c.speakerEnabled ? Colors.black87 : Colors.white,
            onTap: c.toggleSpeaker,
          ),
      ],
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.onTap,
    this.iconColor = Colors.white,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkResponse(
          onTap: onTap,
          radius: 34,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: backgroundColor,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 28),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    );
  }
}
