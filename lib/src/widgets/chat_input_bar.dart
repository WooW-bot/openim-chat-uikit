import 'dart:convert';

import 'package:flutter/material.dart';

import '../theme/chat_theme.dart';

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
          icon: Icons.photo,
          label: '照片',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onPickImage?.call();
          },
        ),
      if (widget.onTakePhoto != null)
        _PanelItem(
          icon: Icons.camera_alt,
          label: '拍摄',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onTakePhoto?.call();
          },
        ),
      if (widget.onVideoCallTap != null || widget.onVoiceCallTap != null)
        _PanelItem(
          icon: Icons.videocam_rounded,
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
          icon: Icons.location_on,
          label: '位置',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onPickLocation?.call();
          },
        ),
      if (widget.onPickCard != null)
        _PanelItem(
          icon: Icons.contact_page_outlined,
          label: '个人名片',
          theme: theme,
          onTap: () {
            setState(() => _panel = _InputPanel.none);
            widget.onPickCard?.call();
          },
        ),
      if (widget.onPickFile != null)
        _PanelItem(
          icon: Icons.folder,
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
                        icon: Icon(
                          _voiceMode
                              ? Icons.keyboard_outlined
                              : Icons.keyboard_voice_outlined,
                          color: theme.primaryTextColor,
                          size: 25,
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
                        icon: Icon(
                          _panel == _InputPanel.emoji
                              ? Icons.keyboard_outlined
                              : Icons.sentiment_satisfied_alt_outlined,
                          color: theme.primaryTextColor,
                          size: 26,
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
                          icon: Icon(
                            Icons.add_circle_outline_rounded,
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
      onLongPressStart: (_) {
        setState(() {
          _recording = true;
          _cancelRecording = false;
        });
        widget.onRecordStart?.call();
      },
      onLongPressMoveUpdate: (details) {
        final shouldCancel = details.localOffsetFromOrigin.dy < -50;
        if (shouldCancel != _cancelRecording) {
          setState(() => _cancelRecording = shouldCancel);
        }
      },
      onLongPressEnd: (_) {
        final cancelled = _cancelRecording;
        setState(() {
          _recording = false;
          _cancelRecording = false;
        });
        widget.onRecordStop?.call(cancelled);
      },
      onLongPressCancel: () {
        if (!_recording) return;
        setState(() {
          _recording = false;
          _cancelRecording = false;
        });
        widget.onRecordStop?.call(true);
      },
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

  void _showCallActionSheet(BuildContext context, ChatThemeData theme) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: theme.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.videocam_outlined, color: theme.primaryTextColor),
              title: Text(
                '视频通话',
                style: TextStyle(color: theme.primaryTextColor, fontSize: 16),
              ),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                widget.onVideoCallTap?.call();
              },
            ),
            Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
            ListTile(
              leading: Icon(Icons.call_outlined, color: theme.primaryTextColor),
              title: Text(
                '语音通话',
                style: TextStyle(color: theme.primaryTextColor, fontSize: 16),
              ),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                widget.onVoiceCallTap?.call();
              },
            ),
            Container(height: 8, color: theme.pageBackground),
            ListTile(
              title: Text(
                '取消',
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.primaryTextColor, fontSize: 16),
              ),
              onTap: () => Navigator.of(sheetCtx).pop(),
            ),
          ],
        ),
      ),
    );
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
    required this.icon,
    required this.label,
    required this.theme,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final ChatThemeData theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
            child: Icon(
              icon,
              color: theme.primaryTextColor.withValues(alpha: 0.72),
              size: 28,
            ),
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
