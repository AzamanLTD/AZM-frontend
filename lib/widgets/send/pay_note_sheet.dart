// =============================================================================
// AZAMAN — PAY NOTE
//
// The note line under the amount: one tap opens a small sheet with a text
// field and a row of emoji. The note is the transfer's reference, shown as
// the subtitle of the money bubble. It lives in a sheet (not inline) so the
// OS keyboard never fights the amount keypad for the lower screen.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/scale_tap.dart';

/// The longest note the transfer carries.
const int kPayNoteMaxLength = 140;

const List<String> kPayNoteEmoji = [
  '🍽️',
  '🚕',
  '🛒',
  '🎁',
  '🏠',
  '⛽',
  '🙏',
  '❤️',
  '🎉',
  '💼',
];

/// Opens the note sheet. Returns the new note (possibly empty), or null if
/// dismissed without saving.
Future<String?> showPayNoteSheet(
  BuildContext context, {
  String initial = '',
  bool requirePurpose = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) =>
        _PayNoteSheet(initial: initial, requirePurpose: requirePurpose),
  );
}

/// The one line under the amount: "For what?" until a note exists.
class PayNoteLine extends StatelessWidget {
  const PayNoteLine({
    super.key,
    required this.note,
    required this.onTap,
    required this.ink,
    required this.muted,
    this.fill,
  });

  final String note;
  final VoidCallback onTap;
  final Color ink;
  final Color muted;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final hasNote = note.isNotEmpty;
    return ScaleTap(
      key: const ValueKey('pay-note-line'),
      onTap: onTap,
      child: Semantics(
        button: true,
        label: hasNote ? 'Note: $note. Edit.' : 'Add a note',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, maxWidth: 300),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: fill,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(HugeIconsStroke.smile, size: 18, color: muted),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    hasNote ? note : 'For what?',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.body.copyWith(
                      color: hasNote ? ink : muted,
                      fontWeight: hasNote ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PayNoteSheet extends ConsumerStatefulWidget {
  const _PayNoteSheet({required this.initial, required this.requirePurpose});
  final bool requirePurpose;
  final String initial;

  @override
  ConsumerState<_PayNoteSheet> createState() => _PayNoteSheetState();
}

class _PayNoteSheetState extends ConsumerState<_PayNoteSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _empty = false;

  void _save() {
    final value = _controller.text.trim();
    if (widget.requirePurpose && value.isEmpty) {
      setState(() => _empty = true);
      return;
    }
    Navigator.of(context).pop(value);
  }

  void _addEmoji(String e) {
    final next = '${_controller.text}$e';
    if (next.length > kPayNoteMaxLength) return;
    if (_empty) setState(() => _empty = false);
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final safe = MediaQuery.of(context).padding.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(20, 14, 20, 16 + safe),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.requirePurpose
                  ? 'What is this payment for?'
                  : 'Add a note',
              style: AzText.title.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('pay-note-field'),
              controller: _controller,
              autofocus: true,
              maxLength: kPayNoteMaxLength,
              maxLines: 2,
              minLines: 1,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              onChanged: (text) {
                if (_empty && text.trim().isNotEmpty) {
                  setState(() => _empty = false);
                }
              },
              style: TextStyle(color: colors.textPrimary, fontSize: 16),
              decoration: InputDecoration(
                errorText: _empty ? 'Enter a short purpose to continue.' : null,
                hintText: 'Lunch, rent, thanks…',
                hintStyle: TextStyle(color: colors.textTertiary),
                counterText: '',
                filled: true,
                fillColor: colors.softSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: kPayNoteEmoji.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ScaleTap(
                  key: ValueKey('pay-note-emoji-$i'),
                  onTap: () => _addEmoji(kPayNoteEmoji[i]),
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: colors.softSurface,
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                    child: Text(
                      kPayNoteEmoji[i],
                      style: const TextStyle(fontSize: 22),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            ScaleTap(
              key: const ValueKey('pay-note-save'),
              onTap: _save,
              child: Container(
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.textPrimary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Save',
                  style: AzText.body.copyWith(
                    color: colors.surface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
