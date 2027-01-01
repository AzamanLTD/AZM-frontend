import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/widgets/chat/message_input_style.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// A search field on the upper tone. The page owns the controller, query
/// scope and results. A larger text scale can grow the surface vertically.
class AzSearchField extends StatelessWidget {
  const AzSearchField({
    super.key,
    required this.tone,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.focusNode,
    this.autofocus = false,
    this.fieldKey,
    this.clearKey,
    this.onClear,
    this.onSubmitted,
  });

  final AzTwoTone tone;
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final bool autofocus;
  final Key? fieldKey;
  final Key? clearKey;
  final VoidCallback? onClear;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tone.chipFill,
        borderRadius: BorderRadius.circular(24),
      ),
      child: TextField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        enableSuggestions: false,
        autocorrect: false,
        enableIMEPersonalizedLearning: false,
        textInputAction: TextInputAction.search,
        cursorColor: ink,
        style: messageInputStyle(ink),
        decoration:
            messageInputDecoration(
              hint: hint,
              hintColor: tone.upper.textSecondary,
            ).copyWith(
              constraints: const BoxConstraints(minHeight: 48),
              prefixIcon: Icon(HugeIconsStroke.search01, color: ink, size: 19),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      key: clearKey,
                      tooltip: 'Clear search',
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      icon: Icon(
                        HugeIconsStroke.cancel01,
                        color: ink,
                        size: 19,
                      ),
                      onPressed: () {
                        onClear?.call();
                        controller.clear();
                        onChanged('');
                      },
                    ),
            ),
      ),
    );
  }
}
