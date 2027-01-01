// =============================================================================
// AZAMAN — THE SHORT MESSAGE AT THE BOTTOM
//
// One look for "Saved", "Could not send" and "Copied". The words carry the
// meaning; a small picture says whether it went well. The bar is the ink of
// the page turned round, so it stands out on both tones, in light and dark,
// and under every card colour. Red and green blocks behind white words did
// not: white on the green is under 3 to 1.
//
//   ScaffoldMessenger.of(context).showSnackBar(azMessage('Saved'));
//   ... azMessage('Could not save', kind: AzMessageKind.problem)
//
// It stays four seconds, or longer when a caller asks for longer. Ordinary messages never
// stay shorter: two seconds is too little to read a sentence.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/theme/az_radius.dart';

enum AzMessageKind {
  /// Something to know: "Copied".
  plain,

  /// The server confirmed it.
  done,

  /// It worked in part, or its result is not known yet.
  care,

  /// It did not work.
  problem,
}

const Duration kAzMessageStay = Duration(seconds: 4);

SnackBar azMessage(
  String text, {
  Key? key,
  AzMessageKind kind = AzMessageKind.plain,
  SnackBarAction? action,
  bool? persist,
  Duration stay = kAzMessageStay,
}) => _messageBar(
  text,
  key: key,
  kind: kind,
  action: action,
  persist: persist,
  duration: stay < kAzMessageStay ? kAzMessageStay : stay,
);

/// Brief acknowledgement over the bag, which remains available after dismissal.
SnackBar azCartAdded(String productName, {SnackBarAction? action}) =>
    _messageBar(
      '$productName added to your cart',
      kind: AzMessageKind.plain,
      action: action,
      persist: false,
      duration: const Duration(seconds: 2),
    );

SnackBar _messageBar(
  String text, {
  Key? key,
  required AzMessageKind kind,
  SnackBarAction? action,
  bool? persist,
  required Duration duration,
}) => SnackBar(
  key: key,
  behavior: SnackBarBehavior.floating,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AzRadius.lg),
  ),
  duration: duration,
  action: action,
  persist: persist,
  content: AzMessageLine(text, kind: kind),
);

/// The words with their small picture.
class AzMessageLine extends StatelessWidget {
  const AzMessageLine(this.text, {super.key, this.kind = AzMessageKind.plain});

  final String text;
  final AzMessageKind kind;

  @override
  Widget build(BuildContext context) {
    final icon = switch (kind) {
      AzMessageKind.plain => null,
      AzMessageKind.done => HugeIconsSolid.checkmarkCircle02,
      AzMessageKind.care => HugeIconsSolid.informationCircle,
      AzMessageKind.problem => HugeIconsSolid.alertCircle,
    };
    if (icon == null) return Text(text);
    return Row(
      children: [
        // The words already say it.
        ExcludeSemantics(child: Icon(icon, size: 20, color: _ink(context))),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    );
  }

  /// Bright on the dark bar, deep on the light one: 4.5 to 1 or better.
  Color? _ink(BuildContext context) {
    final onDark = Theme.of(context).brightness == Brightness.light;
    return switch (kind) {
      AzMessageKind.plain => null,
      AzMessageKind.done =>
        onDark ? const Color(0xFF5EE3A1) : const Color(0xFF0B6B43),
      AzMessageKind.care =>
        onDark ? const Color(0xFFFFC86B) : const Color(0xFF8A4B00),
      AzMessageKind.problem =>
        onDark ? const Color(0xFFFF9C94) : const Color(0xFFB3261E),
    };
  }
}
