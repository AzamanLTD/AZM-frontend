// AZAMAN — LOCKED MONEY SURFACE
//
// What a member sees in place of money while the local gate is locked. The
// sensitive content is NOT built and NOT painted: this is a replacement, not
// a blur over a live number, so no amount can leak through semantics, screen
// readers, screenshots of the widget tree or the accessibility tree.
//
// Tapping it opens the unlock page, the one the launcher opens. What was hidden
// is then shown; nothing else happens by itself, so nobody pays an amount they
// had not seen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';

class LockedMoneySurface extends ConsumerWidget {
  const LockedMoneySurface({
    super.key,
    this.message = 'Your money is locked',
    this.hint = 'Tap to unlock.',
    this.compact = false,
  });

  final String message;
  final String hint;

  /// Compact drops the body hint, for tight rows inside existing furniture.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;

    return Semantics(
      button: true,
      label: message,
      hint: hint,
      child: GestureDetector(
        key: const ValueKey('locked-money-surface'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AzamanHaptics.nav();
          askForMoney(context);
        },
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                HugeIconsStroke.squareLock01,
                size: 22,
                color: colors.mutedAccent,
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: AzText.title.copyWith(color: colors.textPrimary),
              ),
              if (!compact) ...[
                const SizedBox(height: 4),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: AzText.caption.copyWith(color: colors.textTertiary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Renders [child] only when the money gate is unlocked.
class MoneyLockGate extends ConsumerWidget {
  const MoneyLockGate({
    super.key,
    required this.child,
    this.compact = false,
    this.message,
    this.hint,
    this.height,
    this.unlockHere = true,
  });

  final Widget child;
  final bool compact;

  /// Every gate opens the unlock page over whatever it is in, a sheet too. Kept
  /// because the sheets that needed to ask for it still say so.
  final bool unlockHere;
  final String? message;
  final String? hint;

  /// Optional fixed height for the locked replacement. Surfaces that have a
  /// size contract of their own (the 180dp balance deck) pass it so the gate
  /// never collapses layout while locked.
  final double? height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(moneyAccessProvider);
    if (access.canViewMoney) return child;
    final locked = LockedMoneySurface(
      compact: compact,
      message: message ?? 'Your money is locked',
      hint: hint ?? 'Tap to unlock.',
    );
    if (height == null) return locked;
    return SizedBox(height: height, child: locked);
  }
}

/// Money as TEXT, gated.
///
/// A figure buried in a sentence is still money: masking the headline while
/// `GHS 1,250.00 / 5,000.00` sits under a progress bar leaks the same fact.
/// This renders the figure only while the money gate is open; while it is
/// closed the surface shows a mask and the semantics carry NO digits at all —
/// a screen reader, a screenshot and a widget tree all learn nothing.
class MoneyText extends ConsumerWidget {
  const MoneyText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(moneyAccessProvider).canViewMoney;
    if (visible) {
      return Text(
        text,
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    return Semantics(
      label: 'Hidden while your money is locked',
      excludeSemantics: true,
      child: ExcludeSemantics(
        child: Text(
          '\u2022\u2022\u2022\u2022',
          style: style,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: overflow,
        ),
      ),
    );
  }
}
