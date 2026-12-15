// =============================================================================
// AZAMAN — WALLET DECK HOST  (full edition only)
//
// The balance card and Visa deck on Home, with the PIN-gated card details
// flow. Home mounts it only when the launch edition is OFF: at launch Azaman
// holds no customer money, so Home carries no wallet (15 Dec 2026). The code
// is exactly what Home used to hold inline, moved here unchanged.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/providers/home_shell_active_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/widgets/quiet_depth.dart';
import 'package:azaman/widgets/home/azm_visa_card.dart';
import 'package:azaman/widgets/home/home_balance_card.dart';
import 'package:azaman/widgets/home/money_lock_blocked_feedback.dart';
import 'package:azaman/widgets/home/visa_transfer_seam_control.dart';
import 'package:azaman/widgets/home/wallet_card_deck.dart';

/// Hosts the pull-reveal deck + the PIN-gated card details flow. The deck is
/// the gesture surface; this host owns what "revealed" means downstream:
/// the gate (§6) and the details panel that only mounts after a successful
/// verification.
class WalletDeckHost extends ConsumerStatefulWidget {
  const WalletDeckHost({super.key});

  @override
  ConsumerState<WalletDeckHost> createState() => WalletDeckHostState();
}

class WalletDeckHostState extends ConsumerState<WalletDeckHost>
    with WidgetsBindingObserver {
  bool _detailsUnlocked = false;

  /// The deck's live pose. The transfer clasp (VisaTransferSeamAnchor) is
  /// mounted only while tucked — an out card's own gestures own the deck
  /// surface, and the pocket mouth (the clasp's home) is only exposed in
  /// the tucked pose.
  WalletDeckState _deckState = WalletDeckState.tucked;

  /// STALE-RESULT GUARD (2026-10-16 follow-up): monotonic attempt counter
  /// for the Visa PIN gate. A gate that is pending when the app is
  /// backgrounded, the deck is tucked/switched or the Home tab loses
  /// focus is invalidated by bumping this counter; when the awaited gate
  /// later resolves, only the CURRENT attempt may unlock the details
  /// panel — a delayed successful PIN can never unlock details for a
  /// deck that has already been re-locked.
  int _pinGeneration = 0;

  /// The inner deck handle: the PIN-gate flow, the tab-change re-lock and
  /// the app-lifecycle re-lock all tuck the deck PROGRAMMATICALLY
  /// (audit §6/§7 + the 2026-10-16 pouch-deck lifecycle audit: MainWrapper
  /// keeps Home mounted, so a tab change alone does NOT cover the app being
  /// backgrounded — this host also observes the app lifecycle and returns
  /// the deck to `tucked` on every inactive/paused/hidden transition).
  final GlobalKey<WalletCardDeckState> _deckKey =
      GlobalKey<WalletCardDeckState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // SECURITY (pouch deck): the tucked pouch is the deck's default privacy
    // state. The moment the app loses focus — notification shade, app
    // switcher, background — the deck goes back in the pocket and any
    // unlocked card details are dropped.
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _relockNow();
        break;
      case AppLifecycleState.detached:
      case AppLifecycleState.resumed:
        break;
    }
  }

  // UX pass (2026-10-27): the physical cards' footprint returns to the
  // ORIGINAL deck geometry, 180px (d63a4d4 — the reactive-surface deck PR;
  // the 2026-10-12 refresh had reduced it to 165). The balance card is the
  // product's primary money surface and the founder wants the larger
  // presentation back: the GHS headline, the USDC-equivalent line and the
  // FX status row each get a fixed reserved region inside the taller frame
  // (see BalanceCardGeometry and balance_card_fx.dart). Both cards'
  // contents were originally designed at this height and are audited here
  // again; if a future change needs a different height, revisit BOTH cards,
  // not just this constant.
  static const double _cardHeight = 180;


  /// A locked member reaching for a card: short haptic, one shake, and the
  /// hint that points at the Azaman lock. No pose change, no route, no queued
  /// action — the unlock path stays the launcher.
  void _refuse() {
    if (!mounted) return;
    blockedMoneyAccessFeedback(ref);
    showMoneyLockedHint(context);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final moneyLocked = !ref.watch(moneyAccessProvider).canViewMoney;

    // A relock (background, logout, tab change, explicit lock) must also drop
    // the Visa detail panel and return the deck to the pouch: the gate closing
    // is the same event as _relockNow().
    ref.listen<MoneyAccessController>(moneyAccessProvider, (previous, next) {
      if (!next.canViewMoney) _relockNow();
    });

    // AUDIT §7 — MainWrapper keeps pages mounted, so an unlock can never be
    // treated as indefinitely valid. The INSTANT Home stops being the
    // shell's active tab, sensitive card details re-lock and the deck
    // collapses to the balance-card resting state.
    ref.listen(homeShellActiveProvider, (prev, next) {
      if (!next) _relockNow();
    });

    return MoneyLockShake(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VisaTransferSeamAnchor(
            visible: _deckState == WalletDeckState.tucked,
            // Card Transfer is a protected action: while locked the clasp
            // refuses instead of opening a money route.
            onTransfer: () =>
                moneyLocked ? _refuse() : context.push(AzRoutes.cardTransfer),
            child: WalletCardDeck(
              key: _deckKey,
              cardHeight: _cardHeight,
              // WALLET POUCH follow-up: the old TapHintOverlay is REMOVED —
              // its hand animation played invisibly behind the opaque pouch
              // (the deck's exposed headers already teach tap-to-select).
              // No perpetual ambient animation replaces it.
              balanceCard: const HomeBalanceCard(),
              visaCard: const AzmVisaCard(),
              onStateChanged: _onDeckStateChanged,
              interactionLocked: moneyLocked,
              onLockedInteraction: _refuse,
              onPouchLongPress: () =>
                  openWalletSelectorFrom(context, ref, _deckKey.currentContext),
            ),
          ),
          // §6: sensitive card content appears ONLY after the gate passes.
          if (_detailsUnlocked)
            Padding(
              padding: const EdgeInsets.only(top: AzSpace.md),
              child: Container(
                padding: const EdgeInsets.all(AzSpace.lg),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: AzmCardDetailsPanel(
                  programme: ref.read(azmCardProgrammeProvider),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The single re-lock path: clears the unlock AND returns the deck to
  /// the tucked pouch state.
  void _relockNow() {
    if (!mounted) return;
    // Any in-flight PIN attempt is superseded the moment a re-lock happens.
    _pinGeneration++;
    if (_detailsUnlocked) {
      setState(() => _detailsUnlocked = false);
    }
    _deckKey.currentState?.tuck();
  }

  /// The deck reports every state change; the host owns what each state
  /// means downstream (audit §6).
  Future<void> _onDeckStateChanged(WalletDeckState next) async {
    if (_deckState != next) {
      setState(() => _deckState = next);
    }
    // QUIET DEPTH: the out card is a designated focal surface. While it
    // is out the secondary Home controls recess; when the deck tucks the
    // controls rise and the idle cycle restarts. This rides the REAL
    // deck-state callback — never inferred coordinates or timing.
    final quiet = QuietDepthScope.maybeOf(context);
    if (next == WalletDeckState.tucked) {
      quiet?.exitFocus('wallet-deck');
    } else {
      quiet?.enterFocus('wallet-deck');
    }
    switch (next) {
      case WalletDeckState.tucked:
        // Returned to the pouch (swipe, tap elsewhere, programmatic):
        // a fresh reveal must pass the gate again. Any pending gate is
        // for a deck state that no longer exists — invalidate it.
        _pinGeneration++;
        if (_detailsUnlocked) {
          setState(() => _detailsUnlocked = false);
        }
      case WalletDeckState.balanceOut:
        // The user's own balance card: no gate, but the Visa details
        // panel (if it was ever unlocked) is no longer the active card.
        // A still-pending Visa gate is likewise superseded.
        _pinGeneration++;
        if (_detailsUnlocked) {
          setState(() => _detailsUnlocked = false);
        }
      case WalletDeckState.visaOut:
        // §6: the card programme's sensitive details mount ONLY after the
        // PIN gate passes. The Visa card FACE itself is the demo surface
        // (masked number + SAMPLE disclosure) and carries nothing
        // sensitive.
        if (_detailsUnlocked) return;
        final attempt = _pinGeneration;
        final verified = await showCardPinGate(context);
        if (!mounted) return;
        // The result is only honoured if the attempt is still current AND
        // the deck is still showing the Visa card: a gate that resolves
        // after a re-lock (backgrounding, tab change, tuck, card switch)
        // must never unlock anything.
        if (attempt != _pinGeneration) return;
        if (_deckKey.currentState?.state != WalletDeckState.visaOut) return;
        if (verified) {
          setState(() => _detailsUnlocked = true);
        } else {
          // Gate cancelled/failed: the deck MUST return to the tucked
          // pouch state, not merely clear a flag while the Visa card
          // lingers out.
          _pinGeneration++;
          setState(() => _detailsUnlocked = false);
          _deckKey.currentState?.tuck();
        }
    }
  }
}
