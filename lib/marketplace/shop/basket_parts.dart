// lib/marketplace/shop/basket_parts.dart
// =============================================================================
// PIECES OF THE BASKET that say what the server answered: a line's offer or
// problem, what comes off, the word a customer may type, and which branch.
// =============================================================================

import 'package:azaman/marketplace/shop/basket_price.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart' show ShopBranch;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/offer_words.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// The price of one on a basket line: before, now, and until when.
class BasketUnitPrice extends StatelessWidget {
  const BasketUnitPrice({
    super.key,
    required this.line,
    required this.was,
    required this.colors,
  });

  final BasketLine line;

  /// The price before the offer, when the server named none.
  final String? was;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final before = AzMoney.ghsExact(line.unit ?? was);
    final now = AzMoney.ghsExact(line.now);
    final quiet = TextStyle(fontSize: 13, color: colors.textTertiary);
    if (now == null) return Text('${before ?? '—'} each', style: quiet);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$now each  ',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                if (before != null)
                  TextSpan(
                    text: before,
                    semanticsLabel: 'before $before',
                    style: quiet.copyWith(
                      decoration: TextDecoration.lineThrough,
                      decorationColor: colors.textTertiary,
                    ),
                  ),
              ],
            ),
          ),
          if (untilWords(line.offerEnds) case final until?)
            Text('This price is $until', style: quiet.copyWith(fontSize: 12)),
        ],
      ),
    );
  }
}

/// Why a line cannot be ordered as it is, and the way out in one tap.
class BasketLineProblem extends StatelessWidget {
  const BasketLineProblem({
    super.key,
    required this.line,
    required this.colors,
    required this.onTake,
  });

  final BasketLine line;
  final AzamanColors colors;

  /// Makes the line as many as are left.
  final ValueChanged<int> onTake;

  @override
  Widget build(BuildContext context) {
    final left = line.available ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              line.problem!,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: colors.danger,
              ),
            ),
          ),
          if (left > 0)
            TextButton(
              onPressed: () {
                AzamanHaptics.toggle();
                onTake(left);
              },
              style: TextButton.styleFrom(
                foregroundColor: colors.textPrimary,
                minimumSize: const Size(48, 48),
              ),
              child: Text('Take $left'),
            ),
        ],
      ),
    );
  }
}

/// "Have a code?", folded away until somebody has one.
class BasketCodeField extends StatefulWidget {
  const BasketCodeField({
    super.key,
    required this.colors,
    required this.code,
    required this.answer,
    required this.asking,
    required this.onCode,
  });

  final AzamanColors colors;

  /// The word that was typed, if any.
  final String? code;

  /// What the server said about it.
  final BasketCode? answer;
  final bool asking;
  final ValueChanged<String?> onCode;

  @override
  State<BasketCodeField> createState() => _BasketCodeFieldState();
}

class _BasketCodeFieldState extends State<BasketCodeField> {
  late final _typed = TextEditingController(text: widget.code);
  late bool _open = widget.code != null;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _use() {
    final code = _typed.text.trim();
    if (code.isEmpty) return;
    FocusScope.of(context).unfocus();
    AzamanHaptics.selection();
    widget.onCode(code);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final action = TextButton.styleFrom(
      foregroundColor: colors.textPrimary,
      minimumSize: const Size(64, 48),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    );
    final answer = widget.code == null ? null : widget.answer;
    if (answer?.applied ?? false) {
      return Row(
        children: [
          Icon(HugeIconsStroke.tick02, size: 18, color: colors.textPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'The code ${answer!.code} is used.',
              key: const ValueKey('basket-code-used'),
              style: TextStyle(fontSize: 14, color: colors.textPrimary),
            ),
          ),
          TextButton(
            key: const ValueKey('basket-code-off'),
            onPressed: () {
              _typed.clear();
              setState(() => _open = false);
              widget.onCode(null);
            },
            style: action,
            child: const Text('Take it off'),
          ),
        ],
      );
    }
    if (!_open) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          key: const ValueKey('basket-code-open'),
          onPressed: () => setState(() => _open = true),
          style: action,
          child: const Text('Have a code?'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('basket-code'),
                controller: _typed,
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _use(),
                onChanged: (_) {
                  if (widget.code != null) widget.onCode(null);
                },
                style: TextStyle(color: colors.textPrimary, fontSize: 15),
                decoration: InputDecoration(
                  labelText: 'Code',
                  labelStyle: TextStyle(color: colors.textTertiary),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('basket-code-use'),
              onPressed: widget.asking && widget.code != null ? null : _use,
              style: action,
              child: const Text('Use it'),
            ),
          ],
        ),
        if (answer?.message case final why?)
          Semantics(
            liveRegion: true,
            child: Text(
              why,
              key: const ValueKey('basket-code-no'),
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: colors.danger,
              ),
            ),
          ),
      ],
    );
  }
}

/// Which branch packs the order, asked when the shop has several.
class BasketBranches extends StatelessWidget {
  const BasketBranches({
    super.key,
    required this.branches,
    required this.chosen,
    required this.delivery,
    required this.colors,
    required this.onBranch,
  });

  final List<ShopBranch> branches;
  final String? chosen;
  final bool delivery;
  final AzamanColors colors;
  final ValueChanged<String> onBranch;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        delivery ? 'Which branch sends it?' : 'Which branch do you go to?',
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.divider.withValues(alpha: 0.55)),
        ),
        child: Column(
          children: [
            for (final b in branches)
              MergeSemantics(
                child: Semantics(
                  button: true,
                  selected: b.id == chosen,
                  child: InkWell(
                    key: ValueKey('cart-branch-${b.id}'),
                    onTap: () {
                      AzamanHaptics.toggle();
                      onBranch(b.id);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(
                            b.id == chosen
                                ? HugeIconsSolid.checkmarkCircle02
                                : HugeIconsStroke.circle,
                            size: 20,
                            color: b.id == chosen
                                ? colors.textPrimary
                                : colors.textTertiary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  b.label,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                if (b.address case final at?)
                                  Text(
                                    at,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 12.5,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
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
}
