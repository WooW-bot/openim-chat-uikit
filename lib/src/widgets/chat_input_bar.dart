import 'package:flutter/material.dart';

import '../theme/chat_theme.dart';

/// WeChat-style `#F7F7F7` bottom input bar with quote preview strip, built-in
/// emoji panel, and 4-column attachment tray (`照片/拍摄/位置/文件`).
class ChatInputBar extends StatefulWidget {
  const ChatInputBar({
    super.key,
    required this.onSend,
    this.onPickImage,
    this.onTakePhoto,
    this.onPickLocation,
    this.onPickFile,
    this.onVoiceTap,
    this.onEmojiTap,
    this.quotingText,
    this.onCancelQuote,
    this.isSending = false,
    this.hintText = '',
  });

  final ValueChanged<String> onSend;
  final VoidCallback? onPickImage;
  final VoidCallback? onTakePhoto;
  final VoidCallback? onPickLocation;
  final VoidCallback? onPickFile;
  final VoidCallback? onVoiceTap;
  final VoidCallback? onEmojiTap;
  final String? quotingText;
  final VoidCallback? onCancelQuote;
  final bool isSending;
  final String hintText;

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

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _hasText = false;
  _InputPanel _panel = _InputPanel.none;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleTextChanged);
    _focusNode.addListener(_handleFocusChanged);
  }

  void _handleTextChanged() {
    final next = _controller.text.trim().isNotEmpty;
    if (next != _hasText) {
      setState(() => _hasText = next);
    }
  }

  void _handleFocusChanged() {
    if (_focusNode.hasFocus && _panel != _InputPanel.none) {
      setState(() => _panel = _InputPanel.none);
    }
  }

  void _togglePanel(_InputPanel target) {
    if (_panel == target) {
      setState(() => _panel = _InputPanel.none);
    } else {
      _focusNode.unfocus();
      setState(() => _panel = target);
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
    if (widget.isSending) return;
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    widget.onSend(text);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTextChanged);
    _focusNode.removeListener(_handleFocusChanged);
    _controller.dispose();
    _focusNode.dispose();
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
    ];
    final showPlus = !_hasText && panelItems.isNotEmpty;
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
                        onPressed: widget.onVoiceTap,
                        icon: Icon(
                          Icons.keyboard_voice_outlined,
                          color: theme.primaryTextColor,
                          size: 25,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        focusNode: _focusNode,
                        minLines: 1,
                        maxLines: 5,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _submit(),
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
                          filled: true,
                          fillColor: theme.inputFillColor,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide.none,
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
                          onPressed:
                              (_hasText && !widget.isSending) ? _submit : null,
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
                  child: Row(
                    children: [
                      for (var i = 0; i < 4; i++)
                        Expanded(
                          child: i < panelItems.length
                              ? panelItems[i]
                              : const SizedBox.shrink(),
                        ),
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
