import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:openim_chat_uikit/openim_chat_uikit.dart';

import '../controllers/voice_room_controller.dart';
import '../models/voice_room_models.dart';

/// Audio-only Clubhouse-style voice room page with host/speaker/audience seats
/// and hand-raise controls driven by [VoiceRoomController].
class VoiceRoomPage extends StatefulWidget {
  const VoiceRoomPage({
    super.key,
    required this.controller,
    this.onShareRoom,
  });

  final VoiceRoomController controller;

  /// Optional handler to share the voice room invitation card (`customType: 903`).
  final void Function(VoiceRoomController controller)? onShareRoom;

  @override
  State<VoiceRoomPage> createState() => _VoiceRoomPageState();
}

class _VoiceRoomPageState extends State<VoiceRoomPage> {
  final TextEditingController _chatCtrl = TextEditingController();
  final FocusNode _chatFocus = FocusNode();
  bool _hasDraft = false;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _chatCtrl.addListener(_onChatDraftChanged);
    widget.controller.addListener(_onControllerChanged);
    widget.controller.join().then((_) {
      if (mounted && !_popped && !widget.controller.isConnected) {
        _popped = true;
        Navigator.of(context).pop(false);
      }
    });
  }

  void _onChatDraftChanged() {
    final next = _chatCtrl.text.trim().isNotEmpty;
    if (next != _hasDraft) {
      setState(() => _hasDraft = next);
    }
  }

  void _sendChat() {
    final text = _chatCtrl.text;
    if (text.trim().isEmpty) return;
    widget.controller.sendChatMessage(text);
    _chatCtrl.clear();
  }

  void _onControllerChanged() {
    if (mounted && !_popped && widget.controller.isDisconnected) {
      _popped = true;
      Navigator.of(context).pop(false);
    }
  }

  @override
  void dispose() {
    _chatCtrl.removeListener(_onChatDraftChanged);
    _chatCtrl.dispose();
    _chatFocus.dispose();
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  Future<void> _leaveAndPop() async {
    if (_popped) return;
    var endRoom = false;
    if (widget.controller.isHost && widget.controller.isConnected) {
      final choice = await showWeChatActionSheet<bool>(
        context: context,
        title: '离开语音房后可选择仅自己离开或关闭房间',
        items: const [
          WeChatActionSheetItem<bool>(label: '仅自己离开', value: false),
          WeChatActionSheetItem<bool>(
            label: '结束语音房',
            value: true,
            isDestructive: true,
          ),
        ],
      );
      if (choice == null || !mounted || _popped) return;
      endRoom = choice;
    }
    _popped = true;
    final nav = Navigator.of(context);
    widget.controller.leave();
    if (mounted) nav.pop(endRoom);
  }

  Future<void> _onTapParticipant(
    VoiceRoomController c,
    VoiceRoomParticipant p,
  ) async {
    if (!c.isHost || p.isLocal) return;
    if (p.role == VoiceRoomRole.speaker) {
      final confirm = await showWeChatActionSheet<bool>(
        context: context,
        title: p.name,
        items: const [
          WeChatActionSheetItem<bool>(
            label: '抱下麦',
            value: true,
            isDestructive: true,
          ),
        ],
      );
      if (confirm == true) {
        await c.demoteToAudience(p.identity);
      }
    } else if (p.role == VoiceRoomRole.audience) {
      final action = await showWeChatActionSheet<String>(
        context: context,
        title: p.handRaised ? '${p.name} 申请上麦' : p.name,
        items: [
          WeChatActionSheetItem<String>(
            label: p.handRaised ? '同意上麦' : '邀请上麦',
            value: 'promote',
          ),
          if (p.handRaised)
            const WeChatActionSheetItem<String>(
              label: '暂不同意',
              value: 'reject',
              isDestructive: true,
            ),
        ],
      );
      if (action == 'promote') {
        await c.promoteToSpeaker(p.identity);
      } else if (action == 'reject') {
        await c.rejectRaiseHand(p.identity);
      }
    }
  }

  void _showHandsSheet(VoiceRoomController c) {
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
            final hands = c.raisedHandParticipants;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '举手申请 (${hands.length})',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (hands.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 32),
                    child: Text(
                      '暂无上麦申请',
                      style: TextStyle(color: Colors.white54, fontSize: 14),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: hands.length,
                      itemBuilder: (_, i) {
                        final p = hands[i];
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: const Color(0xFF3A4150),
                            child: Text(
                              p.name.isNotEmpty ? p.name.characters.first : '?',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                          title: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () => c.rejectRaiseHand(p.identity),
                                child: const Text(
                                  '拒绝',
                                  style: TextStyle(color: Colors.white60),
                                ),
                              ),
                              TextButton(
                                onPressed: () => c.promoteToSpeaker(p.identity),
                                child: const Text(
                                  '同意',
                                  style: TextStyle(color: Color(0xFF07C160)),
                                ),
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
                final onStage = c.onStageParticipants;
                final audience = c.audienceParticipants;
                final handsCount = c.raisedHandParticipants.length;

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
                                  c.roomInfo.title,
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
                                      ? '正在进入语音房...'
                                      : '${c.participants.length} 人在房 · ${c.formattedDuration} · 房号 ${c.roomInfo.roomID}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.7),
                                    fontSize: 12,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '复制房号',
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: c.roomInfo.roomID),
                              );
                              showWeChatToast(
                                context,
                                '已复制房号',
                                icon: Icons.check_circle_outline_rounded,
                              );
                            },
                            icon: const Icon(
                              Icons.copy_rounded,
                              color: Colors.white70,
                              size: 18,
                            ),
                          ),
                          if (widget.onShareRoom != null)
                            IconButton(
                              tooltip: '邀请好友/群',
                              onPressed: () => widget.onShareRoom!(c),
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
                            child: const Text('离开'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '麦上发言 (${onStage.length})',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.75),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (onStage.isEmpty)
                              Center(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 28),
                                  child: Text(
                                    c.isConnecting ? '连接语音房中...' : '等待房主上麦',
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              )
                            else
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 4,
                                  mainAxisSpacing: 16,
                                  crossAxisSpacing: 12,
                                  childAspectRatio: 0.78,
                                ),
                                itemCount: onStage.length,
                                itemBuilder: (_, i) {
                                  final p = onStage[i];
                                  return _SeatTile(
                                    participant: p,
                                    onTap: () => _onTapParticipant(c, p),
                                  );
                                },
                              ),
                            const SizedBox(height: 24),
                            Text(
                              '台下听众 (${audience.length})',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.75),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (audience.isEmpty)
                              const Text(
                                '暂无听众',
                                style: TextStyle(
                                  color: Colors.white38,
                                  fontSize: 13,
                                ),
                              )
                            else
                              Wrap(
                                spacing: 14,
                                runSpacing: 16,
                                children: [
                                  for (final p in audience)
                                    SizedBox(
                                      width: 66,
                                      child: _SeatTile(
                                        participant: p,
                                        compact: true,
                                        onTap: () => _onTapParticipant(c, p),
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Container(
                        margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: c.chatMessages.isEmpty
                            ? const Center(
                                child: Text(
                                  '公屏暂无消息，在下方输入即可发言',
                                  style: TextStyle(
                                    color: Colors.white38,
                                    fontSize: 12.5,
                                  ),
                                ),
                              )
                            : ListView.builder(
                                reverse: true,
                                itemCount: c.chatMessages.length,
                                itemBuilder: (_, i) {
                                  final msg = c.chatMessages[
                                      c.chatMessages.length - 1 - i];
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 3,
                                    ),
                                    child: RichText(
                                      text: TextSpan(
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          height: 1.38,
                                        ),
                                        children: [
                                          if (msg.isHost)
                                            WidgetSpan(
                                              alignment:
                                                  PlaceholderAlignment.middle,
                                              child: Container(
                                                margin: const EdgeInsets.only(
                                                  right: 5,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 1,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFF5B041)
                                                      .withValues(alpha: 0.2),
                                                  borderRadius:
                                                      BorderRadius.circular(3),
                                                ),
                                                child: const Text(
                                                  '房主',
                                                  style: TextStyle(
                                                    color: Color(0xFFF5B041),
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          TextSpan(
                                            text: '${msg.senderName}：',
                                            style: TextStyle(
                                              color: msg.isSelf
                                                  ? const Color(0xFF07C160)
                                                  : (msg.isHost
                                                      ? const Color(0xFFF5B041)
                                                      : Colors.lightBlueAccent),
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          TextSpan(
                                            text: msg.text,
                                            style: const TextStyle(
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                      decoration: const BoxDecoration(
                        color: Color(0xFF1A1D23),
                        border: Border(
                          top: BorderSide(color: Colors.white10, width: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _chatCtrl,
                              focusNode: _chatFocus,
                              textInputAction: TextInputAction.send,
                              maxLength: 200,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                              ),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: '说点什么…',
                                hintStyle: const TextStyle(
                                  color: Colors.white38,
                                  fontSize: 13.5,
                                ),
                                filled: true,
                                fillColor: Colors.white10,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 9,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(20),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                              onSubmitted: (_) {
                                _sendChat();
                                _chatFocus.requestFocus();
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (_hasDraft)
                            GestureDetector(
                              onTap: _sendChat,
                              child: Container(
                                height: 36,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF07C160),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: const Text(
                                  '发送',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            )
                          else ...[
                            if (c.isSpeaker)
                              _CompactVoiceIconButton(
                                icon: c.micEnabled
                                    ? Icons.mic_rounded
                                    : Icons.mic_off_rounded,
                                active: c.micEnabled,
                                onTap: c.toggleMic,
                              )
                            else
                              _CompactVoiceIconButton(
                                icon: Icons.pan_tool_rounded,
                                active: !c.handRaised,
                                onTap: c.toggleRaiseHand,
                              ),
                            const SizedBox(width: 8),
                            _CompactVoiceIconButton(
                              icon: c.speakerEnabled
                                  ? Icons.volume_up_rounded
                                  : Icons.hearing_rounded,
                              active: c.speakerEnabled,
                              onTap: c.toggleSpeaker,
                            ),
                            if (c.isHost) ...[
                              const SizedBox(width: 8),
                              _CompactVoiceIconButton(
                                icon: Icons.pan_tool_outlined,
                                active: handsCount == 0,
                                badgeCount: handsCount,
                                onTap: () => _showHandsSheet(c),
                              ),
                            ] else if (c.isSpeaker) ...[
                              const SizedBox(width: 8),
                              _CompactVoiceIconButton(
                                icon: Icons.arrow_downward_rounded,
                                active: true,
                                onTap: c.stepDown,
                              ),
                            ],
                          ],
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

class _SeatTile extends StatelessWidget {
  const _SeatTile({
    required this.participant,
    required this.onTap,
    this.compact = false,
  });

  final VoiceRoomParticipant participant;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final radius = compact ? 22.0 : 28.0;
    final name = participant.name;
    final isHost = participant.role == VoiceRoomRole.host;
    final ringColor = participant.isSpeaking
        ? const Color(0xFF07C160)
        : (isHost ? const Color(0xFFF5B041) : Colors.transparent);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ringColor, width: 2),
                ),
                child: CircleAvatar(
                  radius: radius,
                  backgroundColor: isHost
                      ? const Color(0xFF4C3B22)
                      : const Color(0xFF323846),
                  child: Text(
                    name.isNotEmpty ? name.characters.first : '?',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 16 : 20,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              if (participant.onStage && !participant.micEnabled)
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFA5151),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.mic_off_rounded,
                      color: Colors.white,
                      size: 11,
                    ),
                  ),
                )
              else if (!participant.onStage && participant.handRaised)
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF5B041),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.pan_tool_rounded,
                      color: Colors.black87,
                      size: 11,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isHost
                ? name
                : (participant.isLocal ? '$name(我)' : name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: compact ? 11 : 12,
            ),
          ),
          if (isHost)
            const Text(
              '房主',
              style: TextStyle(
                color: Color(0xFFF5B041),
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
    );
  }
}

class _CompactVoiceIconButton extends StatelessWidget {
  const _CompactVoiceIconButton({
    required this.icon,
    required this.active,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final bool active;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        InkResponse(
          onTap: onTap,
          radius: 22,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: active ? Colors.white12 : Colors.white,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: active ? Colors.white : Colors.black87,
              size: 19,
            ),
          ),
        ),
        if (badgeCount > 0)
          Positioned(
            right: -3,
            top: -3,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 4.5,
                vertical: 1,
              ),
              decoration: const BoxDecoration(
                color: Color(0xFFFA5151),
                borderRadius: BorderRadius.all(Radius.circular(10)),
              ),
              child: Text(
                badgeCount > 99 ? '99+' : '$badgeCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
