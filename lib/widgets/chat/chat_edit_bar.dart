import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat/message_input_style.dart';

/// Editing uses a separate field so an unsent draft survives cancel and save.
class ChatEditBar extends StatefulWidget {
  const ChatEditBar({
    super.key,
    required this.message,
    this.controller,
    this.onSaving,
    required this.colors,
    required this.onSave,
    required this.onClose,
  });

  final ChatMessage message;
  final TextEditingController? controller;
  final ValueChanged<bool>? onSaving;
  final AzamanColors colors;
  final Future<bool> Function(String) onSave;
  final VoidCallback onClose;

  @override
  State<ChatEditBar> createState() => _ChatEditBarState();
}

class _ChatEditBarState extends State<ChatEditBar> {
  late final _text =
      widget.controller ??
      TextEditingController.fromValue(
        TextEditingValue(
          text: widget.message.text,
          selection: TextSelection.collapsed(
            offset: widget.message.text.length,
          ),
        ),
      );
  bool _saving = false;

  @override
  void dispose() {
    if (widget.controller == null) _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = _text.text.trim();
    if (_saving || value.isEmpty || value == widget.message.text.trim()) return;
    setState(() => _saving = true);
    widget.onSaving?.call(true);
    final accepted = await widget.onSave(value);
    if (!mounted) return;
    if (accepted) {
      widget.onClose();
    } else {
      setState(() => _saving = false);
      widget.onSaving?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    const shape = OutlineInputBorder(
      borderSide: BorderSide.none,
      borderRadius: BorderRadius.all(Radius.circular(20)),
    );
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onClose();
      },
      child: Row(
        children: [
          SizedBox.square(
            dimension: 48,
            child: IconButton(
              tooltip: _saving ? 'Close editor' : 'Cancel edit',
              icon: Icon(HugeIconsStroke.cancel01, color: colors.textSecondary),
              onPressed: widget.onClose,
            ),
          ),
          Expanded(
            child: TextField(
              textCapitalization: TextCapitalization.sentences,
              key: const ValueKey('chat_inline_edit'),
              controller: _text,
              autofocus: true,
              readOnly: _saving,
              maxLines: 4,
              minLines: 1,
              style: messageInputStyle(colors.textPrimary),
              decoration:
                  messageInputDecoration(
                    hintColor: colors.textTertiary,
                    hint: 'Edit message',
                  ).copyWith(
                    labelText: _saving ? 'Saving changes' : 'Edit message',
                    filled: true,
                    fillColor: colors.card,
                    border: shape,
                    enabledBorder: shape,
                    focusedBorder: shape,
                  ),
            ),
          ),
          SizedBox.square(
            dimension: 48,
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _text,
              builder: (_, value, _) {
                final text = value.text.trim();
                return IconButton(
                  tooltip: 'Save edit',
                  color: colors.accent,
                  icon: const Icon(HugeIconsStroke.tick02),
                  onPressed:
                      _saving ||
                          text.isEmpty ||
                          text == widget.message.text.trim()
                      ? null
                      : _save,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
