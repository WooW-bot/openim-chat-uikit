import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/chat_theme.dart';
import 'wechat_action_sheet.dart';
import 'wechat_icon.dart';

/// WeChat-style `#F7F7F7` bottom input bar with:
/// - hold-to-talk voice toggle (slide up to cancel)
/// - quote preview strip
/// - built-in emoji panel
/// - `@` trigger callback for group mentions
/// - 4-column attachment tray (`照片/拍摄/位置/文件`)
class ChatInputBar extends StatefulWidget {
  const ChatInputBar({
    super.key,
    required this.onSend,
    this.controller,
    this.focusNode,
    this.onPickImage,
    this.onTakePhoto,
    this.onPickVideo,
    this.onPickLocation,
    this.onPickFile,
    this.onPickCard,
    this.onVoiceCallTap,
    this.onVideoCallTap,
    this.onMeetingTap,
    this.onVoiceTap,
    this.onRecordStart,
    this.onRecordStop,
    this.onRecordCheckPermission,
    this.onEmojiTap,
    this.onAtTyped,
    this.quotingText,
    this.onCancelQuote,
    this.isSending = false,
    this.hintText = '',
    this.maxTextBytes = 32 * 1024,
    this.onTextTooLong,
  });

  final ValueChanged<String> onSend;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final VoidCallback? onPickImage;
  final VoidCallback? onTakePhoto;
  final VoidCallback? onPickVideo;
  final VoidCallback? onPickLocation;
  final VoidCallback? onPickFile;
  final VoidCallback? onPickCard;
  final VoidCallback? onVoiceCallTap;
  final VoidCallback? onVideoCallTap;
  final VoidCallback? onMeetingTap;
  final VoidCallback? onVoiceTap;
  final VoidCallback? onRecordStart;
  final ValueChanged<bool>? onRecordStop;
  /// Optional async permission check run before showing the recording overlay.
  /// Return `false` to abort recording without showing the HUD.
  final Future<bool> Function()? onRecordCheckPermission;
  final VoidCallback? onEmojiTap;
  final VoidCallback? onAtTyped;
  final String? quotingText;
  final VoidCallback? onCancelQuote;
  final bool isSending;
  final String hintText;
  final int maxTextBytes;
  final VoidCallback? onTextTooLong;

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

enum _InputPanel { none, emoji, more }

class _ChatInputBarState extends State<ChatInputBar> {
  static const _emojis = [
    '😀', '😃', '😄', '😁', '😆', '😅', '🤣', '😂',
    '🙂', '😉', '😊', '😇', '🥰', '😍', '😘', '😋',
    '😜', '🤪', '🤨', '😎', '🥳', '😏', '😒', '😔',
    '😢', '😭', '😤', '😡', '🤯', '😳', '🥺', '😱',
    '🤔', '🤭', '🤫', '🤥', '😴', '🤒', '🤮', '🤧',
    '👍', '👎', '👏', '🙌', '🤝', '🙏', '💪', '🎉',
    '❤️', '🧡', '💛', '💚', '💙', '💜', '💔', '✨',
    '🔥', '💯', '🚀', '☕', '🌹', '🎂', '☀️', '🌙',
  ];

  late TextEditingController _controller;
  late bool _ownsController;
  late FocusNode _focusNode;
  late bool _ownsFocusNode;
  bool _hasText = false;
  bool _voiceMode = false;
  bool _recording = false;
  bool _cancelRecording = false;
  int _recordPressToken = 0;
  OverlayEntry? _recordOverlay;
  final ValueNotifier<bool> _recordCancelNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int> _recordSeconds = ValueNotifier<int>(0);
  Timer? _recordTimer;
  String _prevText = '';
  _InputPanel _panel = _InputPanel.none;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? TextEditingController();
    _ownsFocusNode = widget.focusNode == null;
    _focusNode = widget.focusNode ?? FocusNode();
    _prevText = _controller.text;
    _hasText = _controller.text.trim().isNotEmpty;
    _controller.addListener(_handleTextChanged);
    _focusNode.addListener(_handleFocusChanged);
  }

  @override
  void didUpdateWidget(covariant ChatInputBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller &&
        widget.controller != null) {
      _controller.removeListener(_handleTextChanged);
      if (_ownsController) _controller.dispose();
      _ownsController = false;
      _controller = widget.controller!;
      _prevText = _controller.text;
      _hasText = _controller.text.trim().isNotEmpty;
      _controller.addListener(_handleTextChanged);
    }
    if (oldWidget.focusNode != widget.focusNode && widget.focusNode != null) {
      _focusNode.removeListener(_handleFocusChanged);
      if (_ownsFocusNode) _focusNode.dispose();
      _ownsFocusNode = false;
      _focusNode = widget.focusNode!;
      _focusNode.addListener(_handleFocusChanged);
    }
  }

  void _handleTextChanged() {
    final current = _controller.text;
    final next = current.trim().isNotEmpty;
    if (next != _hasText) {
      setState(() => _hasText = next);
    }

    if (widget.onAtTyped != null &&
        current.length == _prevText.length + 1 &&
        current.endsWith('@')) {
      widget.onAtTyped!();
    }
    _prevText = current;
  }

  void _handleFocusChanged() {
    if (_focusNode.hasFocus && _panel != _InputPanel.none) {
      setState(() => _panel = _InputPanel.none);
    }
  }

  void _toggleVoiceMode() {
    if (widget.onRecordStart == null && widget.onRecordStop == null) {
      widget.onVoiceTap?.call();
      return;
    }
    setState(() {
      _voiceMode = !_voiceMode;
      _panel = _InputPanel.none;
      if (_voiceMode) {
        _focusNode.unfocus();
      } else {
        _focusNode.requestFocus();
      }
    });
  }

  void _togglePanel(_InputPanel target) {
    if (_panel == target) {
      setState(() => _panel = _InputPanel.none);
    } else {
      _focusNode.unfocus();
      setState(() {
        _voiceMode = false;
        _panel = target;
      });
    }
  }

  void _insertEmoji(String emoji) {
    final text = _controller.text;
    final sel = _controller.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final next = text.replaceRange(start, end, emoji);
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  void _backspace() {
    final text = _controller.text;
    if (text.isEmpty) return;
    final chars = text.characters.toList()..removeLast();
    final next = chars.join();
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    if (utf8.encode(text).length > widget.maxTextBytes) {
      widget.onTextTooLong?.call();
      return;
    }
    _controller.clear();
    widget.onSend(text);
  }

  @override
  void dispose() {
    _removeRecordOverlay();
    _recordCancelNotifier.dispose();
    _recordSeconds.dispose();
    _controller.removeListener(_handleTextChanged);
    _focusNode.removeListener(_handleFocusChanged);
    if (_ownsController) _controller.dispose();
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ChatThemeData.of(context);
    final panelItems = <Widget>[
      if (widget.onPickImage != null)
        _PanelItem(
          svgIcon: 'panel_photo',
          label: '照片',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onPickImage?.call();
          },
        ),
      if (widget.onTakePhoto != null)
        _PanelItem(
          svgIcon: 'panel_camera',
          label: '拍摄',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onTakePhoto?.call();
          },
        ),
      if (widget.onVideoCallTap != null || widget.onVoiceCallTap != null)
        _PanelItem(
          svgIcon: 'panel_video_call',
          label: widget.onVideoCallTap != null ? '视频通话' : '语音通话',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            if (widget.onVideoCallTap != null && widget.onVoiceCallTap != null) {
              _showCallActionSheet(context, theme);
            } else if (widget.onVideoCallTap != null) {
              widget.onVideoCallTap?.call();
            } else {
              widget.onVoiceCallTap?.call();
            }
          },
        ),
      if (widget.onPickLocation != null)
        _PanelItem(
          svgIcon: 'panel_location',
          label: '位置',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onPickLocation?.call();
          },
        ),
      if (widget.onPickCard != null)
        _PanelItem(
          svgIcon: 'panel_card',
          label: '个人名片',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onPickCard?.call();
          },
        ),
      if (widget.onPickFile != null)
        _PanelItem(
          svgIcon: 'panel_file',
          label: '文件',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onPickFile?.call();
          },
        ),
      if (widget.onMeetingTap != null)
        _PanelItem(
          icon: Icons.video_call_rounded,
          label: '会议',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onMeetingTap?.call();
          },
        ),
      if (widget.onPickVideo != null)
        _PanelItem(
          icon: Icons.video_library_rounded,
          label: '视频',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onPickVideo?.call();
          },
        ),
    ];
    final showPlus = (_voiceMode || !_hasText) && panelItems.isNotEmpty;
    final quote = widget.quotingText?.trim();

    return ColoredBox(
      color: theme.inputBarBackground,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: theme.dividerColor, width: 0.5),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 34,
                      height: 36,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        onPressed: _toggleVoiceMode,
                        icon: WeChatIcon(
                          _voiceMode ? 'input_keyboard' : 'input_voice',
                          color: theme.primaryTextColor,
                          size: 27,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _voiceMode
                          ? _buildHoldToTalk(theme)
                          : DecoratedBox(
                              decoration: BoxDecoration(
                                color: theme.inputFillColor,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: TextField(
                                controller: _controller,
                                focusNode: _focusNode,
                                cursorColor: theme.primaryColor,
                                minLines: 1,
                                maxLines: 5,
                                textInputAction: TextInputAction.send,
                                onEditingComplete: () {
                                  _submit();
                                  if (!_focusNode.hasFocus) {
                                    _focusNode.requestFocus();
                                  }
                                },
                                style: TextStyle(
                                  color: theme.primaryTextColor,
                                  fontSize: 15,
                                ),
                                decoration: InputDecoration(
                                  hintText: widget.hintText,
                                  hintStyle: TextStyle(
                                    color: theme.hintTextColor,
                                    fontSize: 15,
                                  ),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 9,
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 34,
                      height: 36,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        onPressed: widget.onEmojiTap ??
                            () => _togglePanel(_InputPanel.emoji),
                        icon: WeChatIcon(
                          _panel == _InputPanel.emoji
                              ? 'input_keyboard'
                              : 'input_emoji',
                          color: theme.primaryTextColor,
                          size: 27,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    if (showPlus)
                      SizedBox(
                        width: 34,
                        height: 36,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => _togglePanel(_InputPanel.more),
                          icon: WeChatIcon(
                            'input_add',
                            color: theme.primaryTextColor,
                            size: 27,
                          ),
                        ),
                      )
                    else
                      SizedBox(
                        height: 36,
                        child: ElevatedButton(
                          onPressed: _hasText ? _submit : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: theme.primaryColor,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor:
                                theme.primaryColor.withValues(alpha: 0.35),
                            disabledForegroundColor: Colors.white70,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          child: const Text(
                            '发送',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (quote != null && quote.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(46, 0, 12, 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: theme.dividerColor.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            quote,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.secondaryTextColor,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: widget.onCancelQuote,
                          child: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: theme.secondaryTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_panel == _InputPanel.emoji) ...[
                Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
                _buildEmojiPanel(theme),
              ] else if (_panel == _InputPanel.more &&
                  panelItems.isNotEmpty) ...[
                Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 20,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var start = 0;
                          start < panelItems.length;
                          start += 4) ...[
                        if (start > 0) const SizedBox(height: 16),
                        Row(
                          children: [
                            for (var i = start; i < start + 4; i++)
                              Expanded(
                                child: i < panelItems.length
                                    ? panelItems[i]
                                    : const SizedBox.shrink(),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static const int _maxRecordSeconds = 60;

  void _finishRecording({required bool cancelled}) {
    _recordPressToken++;
    if (!_recording) return;
    _removeRecordOverlay();
    if (mounted) {
      setState(() {
        _recording = false;
        _cancelRecording = false;
      });
    } else {
      _recording = false;
      _cancelRecording = false;
    }
    widget.onRecordStop?.call(cancelled);
  }

  void _showRecordOverlay() {
    _removeRecordOverlay();
    _recordCancelNotifier.value = false;
    _recordSeconds.value = 0;
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = _recordSeconds.value + 1;
      if (next >= _maxRecordSeconds) {
        _finishRecording(cancelled: _cancelRecording);
        return;
      }
      _recordSeconds.value = next;
    });
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _recordOverlay = OverlayEntry(
      builder: (_) => _WeChatVoiceRecordOverlay(
        cancelNotifier: _recordCancelNotifier,
        secondsNotifier: _recordSeconds,
        maxSeconds: _maxRecordSeconds,
      ),
    );
    overlay.insert(_recordOverlay!);
  }

  void _removeRecordOverlay() {
    _recordTimer?.cancel();
    _recordTimer = null;
    _recordOverlay?.remove();
    _recordOverlay = null;
  }

  Widget _buildHoldToTalk(ChatThemeData theme) {
    final bgColor = _recording
        ? (_cancelRecording
            ? theme.dangerColor.withValues(alpha: 0.16)
            : theme.dividerColor)
        : theme.inputFillColor;
    final label = _recording
        ? (_cancelRecording ? '松开 取消' : '松开 发送')
        : '按住 说话';

    return GestureDetector(
      onTap: () {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('说话时间太短'),
              duration: Duration(milliseconds: 1200),
            ),
          );
      },
      onLongPressStart: (_) async {
        final token = ++_recordPressToken;
        if (widget.onRecordCheckPermission != null) {
          final allowed = await widget.onRecordCheckPermission!();
          if (!mounted || token != _recordPressToken || !allowed) return;
        }
        HapticFeedback.lightImpact();
        setState(() {
          _recording = true;
          _cancelRecording = false;
        });
        _showRecordOverlay();
        widget.onRecordStart?.call();
      },
      onLongPressMoveUpdate: (details) {
        if (!_recording) return;
        final shouldCancel = details.localOffsetFromOrigin.dy < -50;
        if (shouldCancel != _cancelRecording) {
          HapticFeedback.selectionClick();
          _recordCancelNotifier.value = shouldCancel;
          setState(() => _cancelRecording = shouldCancel);
        }
      },
      onLongPressEnd: (_) => _finishRecording(cancelled: _cancelRecording),
      onLongPressCancel: () => _finishRecording(cancelled: true),
      child: Container(
        height: 36,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(6),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: _cancelRecording ? theme.dangerColor : theme.primaryTextColor,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Future<void> _showCallActionSheet(
    BuildContext context,
    ChatThemeData theme,
  ) async {
    final choice = await showWeChatActionSheet<String>(
      context: context,
      items: const [
        WeChatActionSheetItem(label: '视频通话', value: 'video'),
        WeChatActionSheetItem(label: '语音通话', value: 'audio'),
      ],
    );
    if (choice == 'video') {
      widget.onVideoCallTap?.call();
    } else if (choice == 'audio') {
      widget.onVoiceCallTap?.call();
    }
  }

  Widget _buildEmojiPanel(ChatThemeData theme) {
    return SizedBox(
      height: 220,
      child: Column(
        children: [
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 8,
                mainAxisSpacing: 6,
                crossAxisSpacing: 4,
              ),
              itemCount: _emojis.length,
              itemBuilder: (_, index) {
                final emoji = _emojis[index];
                return GestureDetector(
                  onTap: () => _insertEmoji(emoji),
                  child: Center(
                    child: Text(emoji, style: const TextStyle(fontSize: 24)),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                GestureDetector(
                  onTap: _backspace,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: theme.inputFillColor,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Icon(
                      Icons.backspace_outlined,
                      size: 18,
                      color: theme.primaryTextColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelItem extends StatelessWidget {
  const _PanelItem({
    this.icon,
    this.svgIcon,
    required this.label,
    required this.theme,
    required this.onTap,
  });

  final IconData? icon;
  final String? svgIcon;
  final String label;
  final ChatThemeData theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tint = theme.primaryTextColor.withValues(alpha: 0.72);
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: theme.inputFillColor,
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: svgIcon != null
                ? WeChatIcon(svgIcon!, color: tint, size: 28)
                : Icon(icon, color: tint, size: 28),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(color: theme.secondaryTextColor, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// WeChat-style full-screen voice recording HUD overlay:
/// - dark translucent backdrop
/// - green rounded waveform bubble (turns red when dragged up to cancel)
/// - live recording timer & curved bottom "松开 发送" tray
class _WeChatVoiceRecordOverlay extends StatefulWidget {
  const _WeChatVoiceRecordOverlay({
    required this.cancelNotifier,
    required this.secondsNotifier,
    required this.maxSeconds,
  });

  final ValueNotifier<bool> cancelNotifier;
  final ValueNotifier<int> secondsNotifier;
  final int maxSeconds;

  @override
  State<_WeChatVoiceRecordOverlay> createState() =>
      _WeChatVoiceRecordOverlayState();
}

class _WeChatVoiceRecordOverlayState extends State<_WeChatVoiceRecordOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    return IgnorePointer(
      child: Material(
        color: Colors.transparent,
        child: ValueListenableBuilder<bool>(
          valueListenable: widget.cancelNotifier,
          builder: (context, cancelled, _) {
            final bubbleColor = cancelled
                ? const Color(0xFFFA5151)
                : const Color(0xFF95EC69);
            final barColor = cancelled
                ? Colors.white
                : const Color(0xFF1F2B1A).withValues(alpha: 0.72);
            return Stack(
              fit: StackFit.expand,
              children: [
                // Dark translucent scrim
                ColoredBox(
                  color: Colors.black.withValues(alpha: 0.48),
                ),
                // Centered speech bubble + waveform
                Align(
                  alignment: const Alignment(0, 0.25),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ValueListenableBuilder<int>(
                        valueListenable: widget.secondsNotifier,
                        builder: (_, secs, __) {
                          final remaining = widget.maxSeconds - secs;
                          final nearLimit = !cancelled && remaining <= 10;
                          final mm = (secs ~/ 60).toString().padLeft(2, '0');
                          final ss = (secs % 60).toString().padLeft(2, '0');
                          final label = cancelled
                              ? '松开取消发送'
                              : (nearLimit ? '还可以说 $remaining 秒' : '$mm:$ss');
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              label,
                              style: TextStyle(
                                color: cancelled
                                    ? const Color(0xFFFFB5B5)
                                    : (nearLimit
                                        ? const Color(0xFFFFD666)
                                        : Colors.white.withValues(alpha: 0.88)),
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.5,
                              ),
                            ),
                          );
                        },
                      ),
                      Container(
                        width: cancelled ? 120 : 186,
                        height: 68,
                        decoration: BoxDecoration(
                          color: bubbleColor,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.18),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: cancelled
                            ? const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                                size: 32,
                              )
                            : AnimatedBuilder(
                                animation: _waveCtrl,
                                builder: (_, __) => Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: List.generate(13, (i) {
                                    final phase =
                                        (_waveCtrl.value * 2 * math.pi) +
                                            i * 0.55;
                                    final centerWeight =
                                        1.0 - ((i - 6).abs() / 7.5);
                                    final h = 6.0 +
                                        (math.sin(phase).abs() * 18.0 + 4.0) *
                                            centerWeight;
                                    return Container(
                                      width: 3,
                                      height: h,
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: barColor,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    );
                                  }),
                                ),
                              ),
                      ),
                      CustomPaint(
                        size: const Size(18, 9),
                        painter: _BubbleTailPainter(color: bubbleColor),
                      ),
                    ],
                  ),
                ),
                // Bottom WeChat curved arc tray
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        cancelled ? '松开 取消' : '松开 发送',
                        style: TextStyle(
                          color: cancelled
                              ? const Color(0xFFFFB5B5)
                              : Colors.white.withValues(alpha: 0.9),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 12),
                      CustomPaint(
                        size: Size(
                          MediaQuery.sizeOf(context).width,
                          112 + bottomPadding,
                        ),
                        painter: _VoiceArcTrayPainter(
                          color: cancelled
                              ? const Color(0xFF2B2B2B).withValues(alpha: 0.85)
                              : const Color(0xFFEDEDED),
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          height: 112 + bottomPadding,
                          child: Padding(
                            padding: EdgeInsets.only(bottom: bottomPadding),
                            child: Center(
                              child: WeChatIcon(
                                'input_voice',
                                size: 28,
                                color: cancelled
                                    ? Colors.white.withValues(alpha: 0.45)
                                    : const Color(0xFF555555),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BubbleTailPainter extends CustomPainter {
  const _BubbleTailPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _BubbleTailPainter old) => old.color != color;
}

class _VoiceArcTrayPainter extends CustomPainter {
  const _VoiceArcTrayPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 34)
      ..quadraticBezierTo(size.width / 2, -20, size.width, 34)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _VoiceArcTrayPainter old) => old.color != color;
}
