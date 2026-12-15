// =============================================================================
// AZAMAN — PAY MODES
//
// One Pay screen serves four intents. They share the recipient, the amount,
// the keypad and the note; only the person-picking and the final action
// differ:
//
//   send      one friend, moves money now (reviewed, slid, confirmed).
//   request   one friend, asks them for the amount (POST /payment-requests).
//   split     several friends, the amount is the whole bill and everyone,
//             including you, pays an equal share (one request each).
//   payForMe  one friend, asks them to cover the whole amount for you.
//
// Request, split and pay-for-me never move money: they create payment
// requests the other person can accept, so nothing here can show a payment
// as made.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';

enum PayMode { send, request, split, payForMe }

extension PayModeX on PayMode {
  String get label => switch (this) {
    PayMode.send => 'Send',
    PayMode.request => 'Request',
    PayMode.split => 'Split',
    PayMode.payForMe => 'Pay for me',
  };

  /// True when the action creates payment requests instead of moving money.
  bool get isRequest => this != PayMode.send;

  /// True when more than one person is chosen.
  bool get isMulti => this == PayMode.split;
}

/// The segmented switch in the top bar: a quiet track with one filled
/// segment. Uses only the stage skin, so it follows the two tones.
class PayModeSwitch extends StatelessWidget {
  const PayModeSwitch({
    super.key,
    required this.mode,
    required this.onChanged,
    this.enabled = true,
  });

  final PayMode mode;
  final ValueChanged<PayMode> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final skin = AzStageSkin.maybeOf(context);
    final scheme = Theme.of(context).colorScheme;
    final track = skin?.glass ?? scheme.surfaceContainerHighest;
    final ink = skin?.ink ?? scheme.onSurface;
    final selectedFill = skin?.primaryFill ?? scheme.primary;
    final selectedInk = skin?.onPrimary ?? scheme.onPrimary;
    return Semantics(
      container: true,
      label: 'Payment type',
      child: Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: ShapeDecoration(
          color: track,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in PayMode.values)
                _Segment(
                  key: ValueKey('pay-mode-${m.name}'),
                  label: m.label,
                  selected: m == mode,
                  fill: selectedFill,
                  selectedInk: selectedInk,
                  ink: ink,
                  onTap: enabled ? () => onChanged(m) : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.label,
    required this.selected,
    required this.fill,
    required this.selectedInk,
    required this.ink,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color fill;
  final Color selectedInk;
  final Color ink;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: selected ? fill : Colors.transparent,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(17),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: AzText.bodyS.copyWith(
              color: selected ? selectedInk : ink,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
