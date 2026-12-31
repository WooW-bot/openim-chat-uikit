import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

import '../controllers/meeting_controller.dart';

/// Multi-party LiveKit meeting room page driven by [MeetingController].
class MeetingRoomPage extends StatefulWidget {
  const MeetingRoomPage({
    super.key,
    required this.controller,
    this.onShareMeeting,
  });

  final MeetingController controller;
  /// Optional handler to share the meeting invitation card into a chat.
  final void Function(MeetingController controller)? onShareMeeting;

  @override
  State<MeetingRoomPage> createState() => _MeetingRoomPageState();
}

class _MeetingRoomPageState extends State<MeetingRoomPage> {
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    widget.controller.join().then((_) {
      if (mounted && !_popped && !widget.controller.isConnected) {
        _popped = true;
        Navigator.of(context).pop(false);
      }
    });
  }

  void _onControllerChanged() {
    if (mounted && !_popped && widget.controller.isDisconnected) {
      _popped = true;
      Navigator.of(context).pop(false);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  Future<void> _leaveAndPop() async {
    if (_popped) return;
    var endMeeting = false;
    final isCourseTeacher = widget.controller.meeting.kind == 'course' &&
        widget.controller.canEnd;
    if (widget.controller.canEnd && widget.controller.isConnected) {
      final choice = await showWeChatActionSheet<bool>(
        context: context,
        title: isCourseTeacher
            ? '你是本场视频会议的主持人，退出将直接结束会议'
            : '离开会议后可选择仅自己离开或结束全员会议',
        items: isCourseTeacher
            ? const [
                WeChatActionSheetItem<bool>(
                  label: '结束会议',
                  value: true,
                  isDestructive: true,
                ),
              ]
            : const [
                WeChatActionSheetItem<bool>(label: '仅自己离开', value: false),
                WeChatActionSheetItem<bool>(
                  label: '结束会议',
                  value: true,
                  isDestructive: true,
                ),
              ],
      );
      if (choice == null || !mounted || _popped) return;
      endMeeting = choice;
    }
    _popped = true;
    final nav = Navigator.of(context);
    widget.controller.leave();
    if (mounted) nav.pop(endMeeting);
  }

  void _showMembersSheet(MeetingController c) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E222A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: c,
          builder: (_, __) {
            final members = c.participants;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '参会成员 (${members.length})',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: members.length,
                    itemBuilder: (_, i) {
                      final m = members[i];
                      final isHost = m.identity == c.meeting.creatorUserID;
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF3A4150),
                          child: Text(
                            m.name.isNotEmpty ? m.name.characters.first : '?',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        title: Text(
                          '${m.name}${m.isLocal ? ' (我)' : ''}${isHost ? ' · 主持人' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              m.micEnabled
                                  ? Icons.mic_rounded
                                  : Icons.mic_off_rounded,
                              size: 18,
                              color: m.micEnabled
                                  ? Colors.white70
                                  : const Color(0xFFFA5151),
                            ),
                            const SizedBox(width: 10),
                            Icon(
                              m.videoTrack != null
                                  ? Icons.videocam_rounded
                                  : Icons.videocam_off_rounded,
                              size: 18,
                              color: m.videoTrack != null
                                  ? Colors.white70
                                  : Colors.white38,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static const int _tilesPerPage = 9;
  int _currentPage = 0;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leaveAndPop();
        },
        child: Scaffold(
        backgroundColor: const Color(0xFF14161A),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final c = widget.controller;
              final members = c.participants;
              final pageCount = members.isEmpty
                  ? 0
                  : ((members.length - 1) ~/ _tilesPerPage) + 1;
              final safePage = pageCount == 0
                  ? 0
                  : _currentPage.clamp(0, pageCount - 1);

              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.meeting.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                c.isConnecting
                                    ? '正在加入会议...'
                                    : '${members.length} 人参会 · ${c.formattedDuration} · 会议号 ${c.meeting.meetingID}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.7),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '复制会议号',
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: c.meeting.meetingID),
                            );
                            showWeChatToast(
                              context,
                              '已复制会议号',
                              icon: Icons.check_circle_outline_rounded,
                            );
                          },
                          icon: const Icon(
                            Icons.copy_rounded,
                            color: Colors.white70,
                            size: 18,
                          ),
                        ),
                        if (widget.onShareMeeting != null)
                          IconButton(
                            tooltip: '邀请好友/群',
                            onPressed: () => widget.onShareMeeting!(c),
                            icon: const Icon(
                              Icons.share_outlined,
                              color: Colors.white70,
                              size: 19,
                            ),
                          ),
                        if (c.isConnecting)
                          const Padding(
                            padding: EdgeInsets.only(right: 8),
                            child: CupertinoActivityIndicator(
                              color: Colors.white,
                              radius: 8,
                            ),
                          ),
                        TextButton(
                          onPressed: _leaveAndPop,
                          style: TextButton.styleFrom(
                            backgroundColor: const Color(0xFFFA5151),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          child: Text(
                            c.meeting.kind == 'course' && c.canEnd
                                ? '结束'
                                : '离开',
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: members.isEmpty
                        ? Center(
                            child: Text(
                              c.isConnecting ? '连接会议中...' : '等待其他成员加入',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 14,
                              ),
                            ),
                          )
                        : Column(
                            children: [
                              Expanded(
                                child: PageView.builder(
                                  itemCount: pageCount,
                                  onPageChanged: (page) {
                                    if (page != _currentPage) {
                                      setState(() => _currentPage = page);
                                    }
                                  },
                                  itemBuilder: (_, pageIndex) {
                                    final start = pageIndex * _tilesPerPage;
                                    final end = (start + _tilesPerPage)
                                        .clamp(0, members.length);
                                    final slice = members.sublist(start, end);
                                    final cols = slice.length <= 1
                                        ? 1
                                        : (slice.length <= 4 ? 2 : 3);
                                    final aspect = slice.length <= 1
                                        ? 0.72
                                        : (slice.length <= 4 ? 0.78 : 0.75);
                                    return GridView.builder(
                                      padding: const EdgeInsets.all(8),
                                      gridDelegate:
                                          SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: cols,
                                        mainAxisSpacing: 8,
                                        crossAxisSpacing: 8,
                                        childAspectRatio: aspect,
                                      ),
                                      itemCount: slice.length,
                                      itemBuilder: (_, i) => _ParticipantTile(
                                        participant: slice[i],
                                      ),
                                    );
                                  },
                                ),
                              ),
                              if (pageCount > 1)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      for (var i = 0; i < pageCount; i++)
                                        Container(
                                          width: i == safePage ? 14 : 6,
                                          height: 6,
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: i == safePage
                                                ? Colors.white
                                                : Colors.white30,
                                            borderRadius:
                                                BorderRadius.circular(3),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _ControlButton(
                          icon: c.micEnabled
                              ? Icons.mic_rounded
                              : Icons.mic_off_rounded,
                          label: c.micEnabled ? '静音' : '取消静音',
                          active: c.micEnabled,
                          onTap: c.toggleMic,
                        ),
                        _ControlButton(
                          icon: c.cameraEnabled
                              ? Icons.videocam_rounded
                              : Icons.videocam_off_rounded,
                          label: c.cameraEnabled ? '关摄像头' : '开摄像头',
                          active: c.cameraEnabled,
                          onTap: c.toggleCamera,
                        ),
                        _ControlButton(
                          icon: Icons.cameraswitch_rounded,
                          label: '翻转',
                          active: true,
                          enabled: c.cameraEnabled,
                          onTap: c.cameraEnabled ? c.switchCamera : null,
                        ),
                        _ControlButton(
                          icon: c.speakerEnabled
                              ? Icons.volume_up_rounded
                              : Icons.hearing_rounded,
                          label: c.speakerEnabled ? '免提' : '听筒',
                          active: c.speakerEnabled,
                          onTap: c.toggleSpeaker,
                        ),
                        _ControlButton(
                          icon: c.screenShareEnabled
                              ? Icons.stop_screen_share_rounded
                              : Icons.screen_share_outlined,
                          label: c.screenShareEnabled ? '停止共享' : '共享屏幕',
                          active: !c.screenShareEnabled,
                          onTap: c.toggleScreenShare,
                        ),
                        _ControlButton(
                          icon: Icons.people_outline_rounded,
                          label: '成员(${members.length})',
                          active: true,
                          onTap: () => _showMembersSheet(c),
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
    ),
    );
  }
}

class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({required this.participant});

  final MeetingParticipant participant;

  @override
  Widget build(BuildContext context) {
    final track = participant.videoTrack;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: participant.isSpeaking
              ? const Color(0xFF07C160)
              : Colors.transparent,
          width: 2,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
          if (track != null)
            VideoTrackRenderer(
              track,
              fit: participant.isScreenSharing
                  ? VideoViewFit.contain
                  : VideoViewFit.cover,
            )
          else
            Container(
              color: const Color(0xFF23272F),
              child: Center(
                child: CircleAvatar(
                  radius: 28,
                  backgroundColor: const Color(0xFF3A4150),
                  child: Text(
                    participant.name.isNotEmpty
                        ? participant.name.characters.first
                        : '?',
                    style: const TextStyle(color: Colors.white, fontSize: 22),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 8,
            bottom: 8,
            right: 8,
            child: Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!participant.micEnabled) ...[
                          const Icon(
                            Icons.mic_off_rounded,
                            color: Color(0xFFFA5151),
                            size: 13,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            '${participant.name}${participant.isLocal ? ' (我)' : ''}${participant.isScreenSharing ? ' · 共享中' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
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

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.active,
    this.enabled = true,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bgColor = !enabled
        ? Colors.white10
        : (active ? Colors.white24 : Colors.white);
    final fgColor = !enabled
        ? Colors.white38
        : (active ? Colors.white : Colors.black87);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkResponse(
          onTap: onTap,
          radius: 26,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: bgColor,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: fgColor,
              size: 21,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          maxLines: 1,
          style: TextStyle(
            color: enabled ? Colors.white70 : Colors.white38,
            fontSize: 10,
          ),
        ),
      ],
    );
  }
}
