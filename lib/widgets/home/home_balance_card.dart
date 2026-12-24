// =============================================================================
// AZAMAN — HOME BALANCE CARD (PRODUCTION WRAPPER)
//
// The seam that puts the redesigned pair (BalanceCardPair) on the REAL
// Home deck: the typed valuation comes from the production adapter
// (balanceCardValuationProvider — authoritative providers only), and
// the deck's large-text affordance rides its familiar 48x48 overlay at
// the card's top-right, marking the SAME nested-gesture guard the frame
// reads so opening the detail sheet NEVER also flips the card. There is
// deliberately no separate right-edge refresh slot: the front face's
// single left-side rate cluster is the ONE status surface.
//
// Nothing fixture lives here: every figure the card renders arrives
// through [BalanceCardValuation] and its documented sources. The old
// BalanceCardPreviewSection is gone from Home entirely (demo and
// non-demo alike).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/widgets/home/azaman_card_face.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/balance_card_valuation_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/home/balance_card_pair.dart';
import 'package:azaman/widgets/home/balance_card_selector.dart';
import 'package:azaman/widgets/home/large_text_deck_sheet.dart'
    show LargeTextDeckButton;
import 'package:azaman/widgets/home/money_lock_blocked_feedback.dart';
import 'package:azaman/widgets/home/money_privacy.dart';

class HomeBalanceCard extends ConsumerStatefulWidget {
  const HomeBalanceCard({super.key, this.recordsOnly = false});
  final bool recordsOnly;

  @override
  ConsumerState<HomeBalanceCard> createState() => _HomeBalanceCardState();
}

class _HomeBalanceCardState extends ConsumerState<HomeBalanceCard> {
  // ONE guard shared by the pair's frame listener and the large-text
  // overlay: a tap on the affordance marks it, the frame sees the mark on
  // pointer-up and cedes the gesture — the card does not flip.
  final ValueNotifier<bool> _flipGuard = ValueNotifier<bool>(false);

  /// The card's own key: the selector needs the card's REAL on-screen rect so
  /// the lift begins exactly where the card sits in the wallet.
  final GlobalKey _cardKey = GlobalKey(debugLabel: 'home-balance-card');

  @override
  void dispose() {
    _flipGuard.dispose();
    super.dispose();
  }

  /// Opens the wallet selector from the card's current position. The rect is
  /// measured from the live render box (never guessed), so the lift starts
  /// at the card the user actually pressed.
  Future<void> _openSelector() =>
      openWalletSelectorFrom(context, ref, _cardKey.currentContext);

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    // THE GATE, INSIDE THE CARD (owner requirement 2026-10-30): the deck stays
    // exactly where it is — same pouch, same artwork, same 180dp geometry.
    // What locks is the money: the figures mask, the flip and the selector
    // refuse, and the large-text sheet (which would print the balance) is not
    // mounted at all.
    final canViewMoney = ref.watch(
      moneyAccessProvider.select((m) => m.canViewMoney),
    );
    final visibility = canViewMoney
        ? MoneyVisibility.visible
        : MoneyVisibility.redacted;
    final colors = theme.colors;
    final variant = theme.cardVariant;

    if (widget.recordsOnly) {
      final ink = kCardPalettes[variant]!.inkPrimary;
      return Semantics(
        button: true,
        hint: canViewMoney ? 'Open records' : 'Unlock money to view records',
        child: GestureDetector(
          key: _cardKey,
          behavior: HitTestBehavior.opaque,
          onLongPress: _openSelector,
          onTap: () {
            if (canViewMoney) {
              context.push(AzRoutes.paymentRequests);
            } else {
              blockedMoneyAccessFeedback(ref);
              showMoneyLockedHint(context);
            }
          },
          child: AzamanCardSurface(
            variant: variant,
            radius: BalanceCardGeometry.radius,
            showChip: false,
            childInsetOverride: const EdgeInsets.fromLTRB(23, 51, 22, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Payment records',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 27,
                          letterSpacing: -.8,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Icon(
                      canViewMoney
                          ? HugeIconsStroke.invoice01
                          : HugeIconsStroke.lockKey,
                      color: ink,
                      size: 19,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            canViewMoney
                                ? 'Receipts and requests'
                                : 'Unlock to view receipts',
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (canViewMoney)
                      Icon(HugeIconsStroke.arrowRight01, size: 19, color: ink),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final valuation = ref.watch(balanceCardValuationProvider);
    return Stack(
      key: _cardKey,
      fit: StackFit.passthrough,
      children: [
        BalanceCardPair(
          key: const ValueKey('home-balance-card-pair'),
          valuation: valuation,
          colors: colors,
          variant: variant,
          flipGuard: _flipGuard,
          onCardLongPress: canViewMoney ? _openSelector : null,
          visibility: visibility,
          onBlockedInteraction: () {
            blockedMoneyAccessFeedback(ref);
            showMoneyLockedHint(context);
          },
        ),
        if (canViewMoney)
          // LARGE-TEXT HIT TARGET — the same card-level 48x48 overlay the
          // retired FlippableBalanceCard hosted: the interactive +
          // semantic target is this transparent overlay, topmost, so a
          // near-miss tap opens the sheet instead of flipping the card.
          Positioned(
            top: 12,
            right: 2,
            width: LargeTextDeckButton.hitExtent,
            height: LargeTextDeckButton.hitExtent,
            child: LargeTextDeckButton(
              flipGuard: _flipGuard,
              ambientScaler: MediaQuery.textScalerOf(context),
            ),
          ),
      ],
    );
  }
}

/// Opens the card and wallet selector, lifting from [anchor]'s on-screen
/// rect: the balance card when the card is pressed, the deck when the pouch
/// is. The rect is measured from the live render box, never guessed; the
/// fallback is used only before the first layout.
Future<void> openWalletSelectorFrom(
  BuildContext context,
  WidgetRef ref,
  BuildContext? anchor,
) async {
  final theme = ref.read(themeProvider);
  final box = anchor?.findRenderObject() as RenderBox?;
  final size = MediaQuery.sizeOf(context);
  final fallback = Rect.fromLTWH(
    16,
    size.height * 0.34,
    size.width - 32,
    BalanceCardGeometry.height,
  );
  final rect = box != null && box.hasSize
      ? box.localToGlobal(Offset.zero) &
            Size(box.size.width, BalanceCardGeometry.height)
      : fallback;
  await showBalanceCardSelector(
    context,
    current: theme.cardVariant,
    originRect: rect,
  );
}
