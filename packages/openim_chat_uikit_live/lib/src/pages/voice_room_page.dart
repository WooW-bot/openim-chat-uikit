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
    this.onMinimize,
  });

  final VoiceRoomController controller;

  /// Optional handler to share the voice room invitation card (`customType: 903`).
  final void Function(VoiceRoomController controller)? onShareRoom;

  /// Optional callback to collapse the voice room into a draggable floating pill.
  final VoidCallback? onMinimize;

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
    if (widget.controller.canEnd && widget.controller.isConnected) {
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

  void _showAudienceSheet(VoiceRoomController c) {
    final palette = _VoiceRoomColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: c,
          builder: (_, __) {
            final audience = c.audienceParticipants;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '台下听众 (${audience.length})',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (audience.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 32),
                    child: Text(
                      '暂无听众',
                      style: TextStyle(
                        color: palette.tertiaryText,
                        fontSize: 14,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: audience.length,
                      itemBuilder: (_, i) {
                        final p = audience[i];
                        return ListTile(
                          onTap: c.isHost && !p.isLocal
                              ? () {
                                  Navigator.of(context).pop();
                                  _onTapParticipant(c, p);
                                }
                              : null,
                          leading: WeChatAvatar(
                            url: p.faceUrl,
                            name: p.name,
                            size: 40,
                            radius: 20,
                            placeholder: ColoredBox(
                              color: palette.avatarPlaceholderBg,
                              child: Center(
                                child: Text(
                                  p.name.isNotEmpty
                                      ? p.name.characters.first
                                      : '?',
                                  style: TextStyle(
                                    color: palette.avatarPlaceholderText,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          title: Text(
                            p.isLocal ? '${p.name}(我)' : p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: palette.primaryText),
                          ),
                          trailing: p.handRaised
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF5B041)
                                        .withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '举手中',
                                    style: TextStyle(
                                      color: palette.hostAccent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                )
                              : null,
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

  void _showHandsSheet(VoiceRoomController c) {
    final palette = _VoiceRoomColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.sheetBg,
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
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (hands.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 32),
                    child: Text(
                      '暂无上麦申请',
                      style: TextStyle(
                        color: palette.tertiaryText,
                        fontSize: 14,
                      ),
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
                          leading: WeChatAvatar(
                            url: p.faceUrl,
                            name: p.name,
                            size: 40,
                            radius: 20,
                            placeholder: ColoredBox(
                              color: palette.avatarPlaceholderBg,
                              child: Center(
                                child: Text(
                                  p.name.isNotEmpty
                                      ? p.name.characters.first
                                      : '?',
                                  style: TextStyle(
                                    color: palette.avatarPlaceholderText,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          title: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: palette.primaryText),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () => c.rejectRaiseHand(p.identity),
                                child: Text(
                                  '拒绝',
                                  style: TextStyle(
                                    color: palette.secondaryText,
                                  ),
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
    final palette = _VoiceRoomColors.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: palette.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leaveAndPop();
        },
        child: Scaffold(
          backgroundColor: palette.bgBottom,
          body: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusScope.of(context).unfocus(),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [palette.bgTop, palette.bgBottom],
                ),
              ),
              child: SafeArea(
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
                          if (widget.onMinimize != null)
                            IconButton(
                              tooltip: '收起',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                              ),
                              onPressed: widget.onMinimize,
                              icon: Icon(
                                Icons.close_fullscreen_rounded,
                                color: palette.primaryText,
                                size: 20,
                              ),
                            ),
                          if (widget.onMinimize != null)
                            const SizedBox(width: 4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.roomInfo.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.primaryText,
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
                                    color: palette.secondaryText,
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
                            icon: Icon(
                              Icons.copy_rounded,
                              color: palette.secondaryText,
                              size: 18,
                            ),
                          ),
                          if (widget.onShareRoom != null)
                            IconButton(
                              tooltip: '邀请好友/群',
                              onPressed: () => widget.onShareRoom!(c),
                              icon: Icon(
                                Icons.share_outlined,
                                color: palette.secondaryText,
                                size: 19,
                              ),
                            ),
                          if (c.isConnecting)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: CupertinoActivityIndicator(
                                color: palette.primaryText,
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
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.42,
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '麦上发言 (${onStage.length})',
                                  style: TextStyle(
                                    color: palette.secondaryText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const Spacer(),
                                if (audience.isNotEmpty)
                                  GestureDetector(
                                    onTap: () => _showAudienceSheet(c),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.chipBg,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.headphones_rounded,
                                            size: 12,
                                            color: palette.secondaryText,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '听众 ${audience.length}',
                                            style: TextStyle(
                                              color: palette.primaryText,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 14,
                                            color: palette.tertiaryText,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (onStage.isEmpty)
                              Center(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 20),
                                  child: Text(
                                    c.isConnecting ? '连接语音房中...' : '等待房主上麦',
                                    style: TextStyle(
                                      color: palette.tertiaryText,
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
                                  mainAxisSpacing: 12,
                                  crossAxisSpacing: 12,
                                  childAspectRatio: 0.62,
                                ),
                                itemCount: onStage.length,
                                itemBuilder: (_, i) {
                                  final p = onStage[i];
                                  return _SeatTile(
                                    participant: p,
                                    palette: palette,
                                    onTap: () => _onTapParticipant(c, p),
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 0.5,
                      color: palette.divider,
                      indent: 16,
                      endIndent: 16,
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: c.chatMessages.isEmpty
                            ? Center(
                                child: Text(
                                  '公屏暂无消息，在下方输入即可发言',
                                  style: TextStyle(
                                    color: palette.tertiaryText,
                                    fontSize: 12.5,
                                  ),
                                ),
                              )
                            : ShaderMask(
                                shaderCallback: (bounds) =>
                                    const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.white,
                                    Colors.white,
                                  ],
                                  stops: [0.0, 0.12, 1.0],
                                ).createShader(bounds),
                                blendMode: BlendMode.dstIn,
                                child: ListView.builder(
                                  reverse: true,
                                  padding: const EdgeInsets.only(
                                    top: 24,
                                    bottom: 8,
                                  ),
                                  itemCount: c.chatMessages.length,
                                  itemBuilder: (_, i) {
                                    final msg = c.chatMessages[
                                        c.chatMessages.length - 1 - i];
                                    return Align(
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                        margin: const EdgeInsets.symmetric(
                                          vertical: 3,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.bubbleBg,
                                          borderRadius:
                                              BorderRadius.circular(10),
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
                                                  alignment: PlaceholderAlignment
                                                      .middle,
                                                  child: Container(
                                                    margin:
                                                        const EdgeInsets.only(
                                                      right: 5,
                                                    ),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 4,
                                                      vertical: 1,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                              0xFFF5B041)
                                                          .withValues(
                                                              alpha: 0.2),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              3),
                                                    ),
                                                    child: Text(
                                                      '房主',
                                                      style: TextStyle(
                                                        color:
                                                            palette.hostAccent,
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w500,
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
                                                          ? palette.hostAccent
                                                          : palette.peerAccent),
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                              TextSpan(
                                                text: msg.text,
                                                style: TextStyle(
                                                  color: palette.primaryText,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                      decoration: BoxDecoration(
                        color: palette.bottomBarBg,
                        border: Border(
                          top: BorderSide(color: palette.divider, width: 0.5),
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
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 14,
                              ),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: '说点什么…',
                                hintStyle: TextStyle(
                                  color: palette.tertiaryText,
                                  fontSize: 13.5,
                                ),
                                filled: true,
                                fillColor: palette.inputBg,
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
                                palette: palette,
                                onTap: c.toggleMic,
                              )
                            else
                              _CompactVoiceIconButton(
                                icon: Icons.pan_tool_rounded,
                                active: !c.handRaised,
                                palette: palette,
                                onTap: c.toggleRaiseHand,
                              ),
                            const SizedBox(width: 8),
                            _CompactVoiceIconButton(
                              icon: c.speakerEnabled
                                  ? Icons.volume_up_rounded
                                  : Icons.hearing_rounded,
                              active: c.speakerEnabled,
                              palette: palette,
                              onTap: c.toggleSpeaker,
                            ),
                            if (c.isHost) ...[
                              const SizedBox(width: 8),
                              _CompactVoiceIconButton(
                                icon: Icons.pan_tool_outlined,
                                active: handsCount == 0,
                                badgeCount: handsCount,
                                palette: palette,
                                onTap: () => _showHandsSheet(c),
                              ),
                            ] else if (c.isSpeaker) ...[
                              const SizedBox(width: 8),
                              _CompactVoiceIconButton(
                                icon: Icons.arrow_downward_rounded,
                                active: true,
                                palette: palette,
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
        ),
      ),
    );
  }
}

class _VoiceRoomColors {
  const _VoiceRoomColors({
    required this.isDark,
    required this.bgTop,
    required this.bgBottom,
    required this.sheetBg,
    required this.bottomBarBg,
    required this.primaryText,
    required this.secondaryText,
    required this.tertiaryText,
    required this.divider,
    required this.chipBg,
    required this.bubbleBg,
    required this.inputBg,
    required this.btnBg,
    required this.btnIcon,
    required this.btnActiveBg,
    required this.btnActiveIcon,
    required this.avatarPlaceholderBg,
    required this.avatarPlaceholderText,
    required this.hostAvatarPlaceholderBg,
    required this.hostAccent,
    required this.peerAccent,
  });

  final bool isDark;
  final Color bgTop;
  final Color bgBottom;
  final Color sheetBg;
  final Color bottomBarBg;
  final Color primaryText;
  final Color secondaryText;
  final Color tertiaryText;
  final Color divider;
  final Color chipBg;
  final Color bubbleBg;
  final Color inputBg;
  final Color btnBg;
  final Color btnIcon;
  final Color btnActiveBg;
  final Color btnActiveIcon;
  final Color avatarPlaceholderBg;
  final Color avatarPlaceholderText;
  final Color hostAvatarPlaceholderBg;
  final Color hostAccent;
  final Color peerAccent;

  static _VoiceRoomColors of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return const _VoiceRoomColors(
        isDark: true,
        bgTop: Color(0xFF172126),
        bgBottom: Color(0xFF0E1418),
        sheetBg: Color(0xFF1B242B),
        bottomBarBg: Color(0xFF121A20),
        primaryText: Colors.white,
        secondaryText: Color(0xB3FFFFFF),
        tertiaryText: Color(0x73FFFFFF),
        divider: Color(0x1AFFFFFF),
        chipBg: Color(0x14FFFFFF),
        bubbleBg: Color(0x12FFFFFF),
        inputBg: Color(0x1AFFFFFF),
        btnBg: Color(0x1FFFFFFF),
        btnIcon: Colors.white,
        btnActiveBg: Colors.white,
        btnActiveIcon: Colors.black87,
        avatarPlaceholderBg: Color(0xFF2E3B46),
        avatarPlaceholderText: Colors.white,
        hostAvatarPlaceholderBg: Color(0xFF4C3B22),
        hostAccent: Color(0xFFF5B041),
        peerAccent: Color(0xFF64B5F6),
      );
    }
    return const _VoiceRoomColors(
      isDark: false,
      bgTop: Color(0xFFF8FAF8),
      bgBottom: Color(0xFFE8F5ED),
      sheetBg: Colors.white,
      bottomBarBg: Color(0xD9FFFFFF),
      primaryText: Color(0xFF1A1A1A),
      secondaryText: Color(0xFF5C6660),
      tertiaryText: Color(0xFF8C9690),
      divider: Color(0x14000000),
      chipBg: Color(0xFFFFFFFF),
      bubbleBg: Color(0xCCFFFFFF),
      inputBg: Color(0xFFF1F3F2),
      btnBg: Color(0xFFFFFFFF),
      btnIcon: Color(0xFF1A1A1A),
      btnActiveBg: Color(0xFF1A1A1A),
      btnActiveIcon: Colors.white,
      avatarPlaceholderBg: Color(0xFFDDE7E0),
      avatarPlaceholderText: Color(0xFF2E4D3A),
      hostAvatarPlaceholderBg: Color(0xFFFCE9C8),
      hostAccent: Color(0xFFD48806),
      peerAccent: Color(0xFF1677B3),
    );
  }
}

class _SeatTile extends StatelessWidget {
  const _SeatTile({
    required this.participant,
    required this.palette,
    required this.onTap,
  });

  final VoiceRoomParticipant participant;
  final _VoiceRoomColors palette;
  final VoidCallback onTap;

  static const double _avatarRadius = 24.0;

  @override
  Widget build(BuildContext context) {
    const avatarSize = _avatarRadius * 2;
    final name = participant.name;
    final isHost = participant.role == VoiceRoomRole.host;
    final ringColor = participant.isSpeaking
        ? const Color(0xFF07C160)
        : (isHost ? palette.hostAccent : Colors.transparent);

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
                child: WeChatAvatar(
                  url: participant.faceUrl,
                  name: name,
                  size: avatarSize,
                  radius: _avatarRadius,
                  placeholder: ColoredBox(
                    color: isHost
                        ? palette.hostAvatarPlaceholderBg
                        : palette.avatarPlaceholderBg,
                    child: Center(
                      child: Text(
                        name.isNotEmpty ? name.characters.first : '?',
                        style: TextStyle(
                          color: isHost
                              ? palette.hostAccent
                              : palette.avatarPlaceholderText,
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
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
          const SizedBox(height: 4),
          Text(
            isHost
                ? name
                : (participant.isLocal ? '$name(我)' : name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.primaryText,
              fontSize: 12,
            ),
          ),
          if (isHost)
            Text(
              '房主',
              style: TextStyle(
                color: palette.hostAccent,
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
    required this.palette,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final bool active;
  final _VoiceRoomColors palette;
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
              color: active ? palette.btnBg : palette.btnActiveBg,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: active ? palette.btnIcon : palette.btnActiveIcon,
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
