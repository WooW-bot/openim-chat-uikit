import 'package:flutter/material.dart';

import '../theme/chat_theme.dart';

/// WeChat-style `#F7F7F7` bottom input bar.
///
/// Displays a green send button when text is non-empty, otherwise swaps to a
/// `+` button that opens the attachment tray when [onPickImage] is provided.
class ChatInputBar extends StatefulWidget {
  const ChatInputBar({
    super.key,
    required this.onSend,
    this.onPickImage,
    this.isSending = false,
    this.hintText = '输入消息...',
  });

  final ValueChanged<String> onSend;
  final VoidCallback? onPickImage;
  final bool isSending;
  final String hintText;

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _hasText = false;
  bool _showPanel = false;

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
    if (_focusNode.hasFocus && _showPanel) {
      setState(() => _showPanel = false);
    }
  }

  void _togglePanel() {
    if (_showPanel) {
      setState(() => _showPanel = false);
    } else {
      _focusNode.unfocus();
      setState(() => _showPanel = true);
    }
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
    final showPlus = !_hasText && widget.onPickImage != null;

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
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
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
                    const SizedBox(width: 8),
                    if (showPlus)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          onPressed: _togglePanel,
                          icon: Icon(
                            Icons.add_circle_outline_rounded,
                            color: theme.primaryTextColor,
                            size: 28,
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
                            padding: const EdgeInsets.symmetric(horizontal: 14),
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
              if (_showPanel) ...[
                Divider(height: 0.5, thickness: 0.5, color: theme.dividerColor),
                SizedBox(
                  height: 120,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: _PanelItem(
                        icon: Icons.photo_library_outlined,
                        label: '相册',
                        theme: theme,
                        onTap: () {
                          setState(() => _showPanel = false);
                          widget.onPickImage?.call();
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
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
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: theme.inputFillColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: theme.primaryTextColor, size: 28),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(color: theme.secondaryTextColor, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
