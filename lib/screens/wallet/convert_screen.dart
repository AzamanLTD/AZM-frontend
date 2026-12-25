import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';
import 'package:azaman/providers/currency_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/launcher_drafts.dart';
import 'package:azaman/widgets/launcher_exit_prompt.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/money_stage/pending_deposit_note.dart';
import 'package:azaman/widgets/pull_down_dismissible_surface.dart';
import 'package:azaman/router/back_layers.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// ============================================================================
/// CONVERT — an honest shell, not a fake converter.
///
/// CAPABILITY GATE: the backend currently has NO server-authoritative
/// conversion quote/accept contract (no swap/convert route, no separate
/// native GHS wallet balance — USDC is the only settled ledger currency;
/// GHS is a display/quote currency). This screen therefore does not and
/// cannot execute a conversion. When the backend ships a real contract:
///   1. flip [kConvertExecutionSupported] to true,
///   2. wire the quote/accept flow against the verified canonical
///      endpoint only — never a guessed one,
///   3. the estimate section stays a display-only aid unless the server
///      returns a binding quote with expiry.
/// The shell, asset rows and estimate rendering below need no rework.
/// ============================================================================
const bool kConvertExecutionSupported = false;

/// The single capability gate the launcher and any future deep link can
/// read to decide how to present Convert. Deliberately not derived from
/// the FX rate, the display preference or any backend field NAME — only
/// a verified conversion contract may flip it.
bool get convertExecutionAvailable => kConvertExecutionSupported;

/// The wall clock this screen's freshness verdicts derive from.
/// Production uses the device clock. Tests substitute a controllable
/// clock so a rate can be made to AGE (and expire) deterministically —
/// the same seam pattern as debugDefaultTargetPlatformOverride. Every
/// freshness computation on this screen goes through it: the estimate
/// verdict, the staleness re-arm and the disclosed ages.
DateTime Function() kConvertNow = () => DateTime.now().toUtc();

/// The Convert screen shell.
///
/// Truthful by construction:
/// • the live FX rate, when usable, is shown ONLY as a NONBINDING
///   estimate — labeled as such, never as a quote or a settled value;
/// • the execution CTA is disabled and mutates nothing while
///   [kConvertExecutionSupported] is false — no provider calls, no
///   optimistic state, no fabricated success;
/// • currency facts come from the canonical catalog/FX source only
///   ([fxRateProvider]); no competing preference path is built here.
///   Global display preference (GHS-first) and executing a conversion
///   remain different concepts — this screen never writes the
///   preference, and the preference never debits a wallet.
class ConvertScreen extends ConsumerStatefulWidget {
  const ConvertScreen({super.key, this.restoredDraft, this.skyPhaseForCaptures = 0});

  /// Pins the sky's drift phase so visual captures are deterministic.
  final double skyPhaseForCaptures;

  /// §C continuation — the draft's amount/direction restored as an
  /// ESTIMATE-FORM draft (§C.2: Convert is display-only; this is never
  /// a pending conversion). The rate is re-observed live on open; a
  /// stored quote is never reused.
  final Map<String, dynamic>? restoredDraft;

  @override
  ConsumerState<ConvertScreen> createState() => _ConvertScreenState();
}

class _ConvertScreenState extends ConsumerState<ConvertScreen> {
  // Amount entry is LOCAL, uncommitted state — typing never touches a
  // provider and never mutates anything.
  final TextEditingController _amountCtrl = TextEditingController();

  // FRESHNESS EDGE — a nonbinding estimate must not keep LOOKING fresh
  // after its observation window has lapsed. The estimate panel's
  // verdict is computed against the CURRENT clock, but nothing rebuilds
  // while the screen sits open, so a screen that outlives its rate's
  // freshness window would keep rendering the live panel. This one-shot
  // timer fires at the snapshot's own staleAt (+50ms scheduling slack)
  // and forces a re-evaluation, flipping the panel to the honest
  // unavailable state at the moment the observation expires. No polling:
  // exactly one armed timer per usable snapshot; disarmed whenever there
  // is nothing left to expire; cancelled on dispose.
  Timer? _stalenessTimer;
  DateTime? _stalenessArmedFor;

  // DIRECTION (Workstream D) — the Binance-style From/To presentation is
  // still a DISPLAY-ONLY estimate tool. Forward (default) reads as
  // 'this many USDC ≈ that many GHS'; reversed reads as 'this many GHS
  // ≈ that many USDC'. Switching direction NEVER relabels digits (the
  // send-screen principle: a typed figure is never silently re-denominated),
  // so the amount field CLEARS on switch — an empty field is honest, a
  // relabelled one is a lie. Nothing about either direction implies a
  // conversion, reservation or balance change: the gate below is what
  // keeps that truthful.
  bool _reversed = false;

  /// §C.1 — is there a meaningful estimate-form draft to keep? A typed
  /// amount on either direction. Empty closes are silent.
  bool get _hasMeaningfulDraftInput => _amountCtrl.text.trim().isNotEmpty;

  Map<String, dynamic> _captureDraft() => {
    'amountRaw': _amountCtrl.text.trim(),
    'reversed': _reversed,
  };

  /// §C.1 — the guarded close through the SHARED launcher prompt. The
  /// draft is an estimate-form draft: resuming re-observes the live
  /// rate, it never restores a quote.
  Future<void> _attemptClose() async {
    if (_hasMeaningfulDraftInput) {
      final user = ref.read(authProvider).user;
      await guardLauncherClose(
        context: context,
        ref: ref,
        userId: user?.id,
        surface: LauncherSurface.convert,
        hasMeaningfulInput: _hasMeaningfulDraftInput,
        capture: _captureDraft,
        // pop, not maybePop: the back layer would ask again.
        doClose: () => Navigator.of(context).pop(),
      );
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _switchDirection() {
    setState(() {
      _reversed = !_reversed;
      _amountCtrl.clear();
    });
  }

  @override
  void initState() {
    super.initState();
    final draft = widget.restoredDraft;
    if (draft != null) {
      // §C resume — amount + direction ONLY. The estimate is recomputed
      // from the live snapshot; an expired observation is never reused.
      _amountCtrl.text = draft['amountRaw']?.toString() ?? '';
      _reversed = draft['reversed'] == true;
    }
  }

  @override
  void dispose() {
    _stalenessTimer?.cancel();
    _amountCtrl.dispose();
    super.dispose();
  }

  /// Arms/keeps the one-shot staleness re-check for [snap]. Idempotent
  /// per distinct expiry moment so rebuilds never stack timers.
  void _armStalenessRecheck(FxRateSnapshot? snap) {
    final staleAt = snap?.staleAt;
    if (snap == null || staleAt == null || !snap.isUsableAt(kConvertNow())) {
      _stalenessTimer?.cancel();
      _stalenessTimer = null;
      _stalenessArmedFor = null;
      return;
    }
    if (_stalenessTimer != null && _stalenessArmedFor == staleAt) return;
    _stalenessTimer?.cancel();
    _stalenessArmedFor = staleAt;
    final delay =
        staleAt.difference(kConvertNow()) + const Duration(milliseconds: 50);
    _stalenessTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      _stalenessArmedFor = null;
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _amountCtrl,
    builder: (context, child) => AzBackLayer(
      active: _hasMeaningfulDraftInput,
      priority: AzBackPriority.form,
      onBack: _attemptClose,
      child: child!,
    ),
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    // The Convert stage (citrus over teal). Every panel here reads the
    // theme's colour scheme, so the subtree gets a stage scheme: a glass
    // surface, the sky's ink as text and primary, hairline outlines.
    final baseTheme = Theme.of(context);
    // The stage wears the app's two tones now (not a sky): the ink is the
    // upper tone's text colour.
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final sky = AzSkyPalette(
      top: tone.upperFill,
      bottom: tone.upperFill,
      lights: const [],
      ink: tone.upper.textPrimary,
      inkMuted: tone.upper.textPrimary.withValues(alpha: 0.62),
      glass: tone.chipFill,
    );
    final dark = baseTheme.brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final theme = baseTheme.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      colorScheme: baseTheme.colorScheme.copyWith(
        surface: dark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.45),
        onSurface: sky.ink,
        onSurfaceVariant: sky.inkMuted,
        primary: sky.ink,
        onPrimary: dark ? const Color(0xFF15121A) : Colors.white,
        outlineVariant: sky.ink.withValues(alpha: dark ? 0.14 : 0.10),
      ),
    );
    final colors = theme.colorScheme;
    final snapshot = ref.watch(fxRateProvider);

    _armStalenessRecheck(snapshot.valueOrNull);

    return PullDownDismissibleSurface(
      // §6: Convert is a transient surface like Receive — a committed
      // downward pull closes it. Nothing is pending on this screen, so
      // the pull is always accepted.
      onDismiss: _attemptClose,
      child: AzMoneyStage(
        mood: AzMoneyMood.convert,
        skyPhase: widget.skyPhaseForCaptures,
        child: Theme(
        data: theme,
        child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          centerTitle: true,
          // WORKSTREAM D SURFACE GRAMMAR — the same X-close top-left as
          // the Send/Withdraw surfaces: one explicit close affordance,
          // no back arrow, matching the launcher grammar this surface
          // family shares. Nothing is in flight here, so it always pops.
          leadingWidth: 68,
          leading: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Center(
              child: Tooltip(
                message: 'Close',
                child: AzStageRoundButton(
                  key: const Key('convert_close'),
                  icon: HugeIconsStroke.cancel01,
                  onTap: _attemptClose,
                  semanticsLabel: 'Close',
                ),
              ),
            ),
          ),
          title: Text(
            'Convert',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              // REFERENCE FIDELITY (Binance Convert) — the From/To
              // card pair with the direction switch rendered as a
              // seam disc centred between them. The OverflowBox slot
              // is exactly the cards' gap: the disc paints over both
              // cards' inner edges while its CENTRE (the tap point)
              // stays inside the slot, so the control is honestly
              // hit-testable — no phantom button painted out of reach.
              _FromPanel(controller: _amountCtrl, reversed: _reversed),
              SizedBox(
                height: 16,
                child: OverflowBox(
                  maxWidth: double.infinity,
                  maxHeight: double.infinity,
                  child: _DirectionSwitchButton(
                    reversed: _reversed,
                    onPressed: _switchDirection,
                  ),
                ),
              ),
              _ToPanel(
                snapshot: snapshot.valueOrNull,
                loading: snapshot.isLoading,
                controller: _amountCtrl,
                reversed: _reversed,
              ),
            ],
          ),
              ),
              // The lower tone: the one action sits on the member's card
              // colour, like Home.
              AzStageLower(
                child: Builder(
                  builder: (lowerContext) {
                    final skin = AzStageSkin.maybeOf(lowerContext);
                    final lowerScheme = skin == null
                        ? colors
                        : colors.copyWith(
                            surface: skin.glass,
                            onSurface: skin.ink,
                            onSurfaceVariant: skin.inkMuted,
                            primary: skin.primaryFill,
                            onPrimary: skin.onPrimary,
                            outlineVariant: skin.hairline,
                          );
                    return Theme(
                      data: theme.copyWith(colorScheme: lowerScheme),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          8,
                          16,
                          16 + bottomInset,
                        ),
                        child: _ExecutionGate(
                          colors: lowerScheme,
                          supported: convertExecutionAvailable,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    ),
    );
  }
}

// §D — FROM PANEL. The amount side of the pair, laid out per the
// Binance reference: 'From' caption with the settled-balance line
// top-right, the fixed asset pill beside the BIG right-aligned amount,
// and 'Max' bottom-right. Ledger truth drives what it can honestly
// say: USDC is the settled currency, so the balance line exists ONLY
// when the canonical balance read has actually loaded (never a
// fabricated figure) and ONLY on the USDC side — GHS has no balance
// to disclose (it is a display/quote currency).
class _FromPanel extends StatelessWidget {
  const _FromPanel({required this.controller, required this.reversed});

  final TextEditingController controller;
  final bool reversed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return _Panel(
      panelKey: const Key('convert_from_panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'From',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (!reversed) const Flexible(child: _UsdcBalanceLine()),
            ],
          ),
          const SizedBox(height: 12),
          // Asset pill (left) beside the BIG right-aligned amount — the
          // reference's core From row. The pair is FIXED (there is
          // exactly one honest pair, USDC ⇄ GHS), so no dropdown caret
          // pretends a picker that does not exist.
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _AssetPill(
                code: reversed ? 'GHS' : 'USDC',
                subLabel: reversed ? 'Display currency' : 'Settled balance',
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _AmountField(controller: controller, reversed: reversed),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Spacer(),
              // IMAGE-A FIDELITY — 'Max' bottom-right in the accent
              // color; rendered only when an honest figure exists.
              if (!reversed) _MaxFillButton(controller: controller),
            ],
          ),
        ],
      ),
    );
  }
}

/// The fixed asset pill on each card: a disc with the currency initial
/// plus the code. Static by contract — USDC is the only settled ledger
/// currency and GHS the only quote currency; a caret here would imply
/// a picker that does not exist.
class _AssetPill extends StatelessWidget {
  const _AssetPill({required this.code, this.textKey, this.subLabel});

  final String code;
  final Key? textKey;
  final String? subLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.primary.withValues(alpha: 0.12),
              ),
              alignment: Alignment.center,
              child: Text(
                code.substring(0, 1),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: colors.primary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              code,
              key: textKey,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
              ),
            ),
          ],
        ),
        if (subLabel != null) ...[
          const SizedBox(height: 2),
          Text(
            subLabel!,
            style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

/// The direction switch, rendered as the SEAM DISC between the From
/// and To cards (REFERENCE FIDELITY: a circular button with vertical
/// swap arrows centred on the pair's seam). A 180° icon rotation over
/// 220ms — under reduced motion the framework snaps it with no transit.
/// It NEVER implies money moved: switching clears the amount (digits
/// are never relabelled) and nothing else on the screen carries a
/// value across the switch.
class _DirectionSwitchButton extends StatelessWidget {
  const _DirectionSwitchButton({
    required this.reversed,
    required this.onPressed,
  });

  final bool reversed;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      key: const Key('convert_direction_switch'),
      button: true,
      tooltip: 'Switch conversion direction. Display only — nothing converts.',
      child: Material(
        color: Color.alphaBlend(
          colors.onSurface.withValues(alpha: 0.08),
          colors.surface,
        ),
        shape: const CircleBorder(),
        elevation: 0,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 44,
            height: 44,
            child: AnimatedRotation(
              turns: reversed ? 0.5 : 0.0,
              duration: const Duration(milliseconds: 220),
              child: Icon(HugeIconsStroke.arrowDataTransferVertical, color: colors.onSurface, size: 24),
            ),
          ),
        ),
      ),
    );
  }
}

/// The settled USDC balance disclosure, read from the canonical balance
/// providers the Home balance card uses. Rendered ONLY when the
/// canonical read has loaded and the figure is a finite non-negative
/// number; every other state is an honest omission.
class _UsdcBalanceLine extends ConsumerWidget {
  const _UsdcBalanceLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readiness = ref.watch(balanceReadinessProvider);
    if (readiness != BalanceReadiness.loaded) {
      return const SizedBox.shrink(key: Key('convert_from_balance_absent'));
    }
    final balance = ref.watch(balanceDataProvider).availableBalance;
    if (!balance.isFinite || balance < 0) {
      return const SizedBox.shrink(key: Key('convert_from_balance_absent'));
    }
    final colors = Theme.of(context).colorScheme;
    // The cedi value of the USDC held, at the live rate. With no usable
    // rate it is an em dash: the USDC figure stays, the cedi value is
    // honestly unavailable, never a stale or invented number.
    final fx = ref.watch(fxRateProvider).valueOrNull;
    final rate = (fx != null && fx.isUsable) ? fx.ghsPerUsdc : null;
    final cedi = rate == null ? '—' : AzMoney.ghs(balance * rate);
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: colors.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              HugeIconsStroke.wallet01,
              size: 13,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '${AzMoney.amount(balance)} USDC',
                key: const Key('convert_from_balance'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          rate == null ? 'GH\u20b5 value — (rate unavailable)' : '\u2248 $cedi',
          key: const Key('convert_from_balance_ghs'),
          style: style.copyWith(fontWeight: FontWeight.w500),
        ),
        PendingDepositNote(color: colors.onSurfaceVariant, center: false),
      ],
    );
  }
}

/// IMAGE-A FIDELITY — 'Max'. Fills the From field with the FULL
/// available USDC balance straight from the canonical read. The control
/// only renders when that read has loaded and is a sane non-negative
/// figure; with no honest number to fill there is no button at all
/// (never a fabricated figure). Filling is a pure text edit — it does
/// not touch money, and the gate below still owns what the screen can
/// actually do.
class _MaxFillButton extends ConsumerWidget {
  const _MaxFillButton({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readiness = ref.watch(balanceReadinessProvider);
    if (readiness != BalanceReadiness.loaded) {
      return const SizedBox.shrink(key: Key('convert_max_absent'));
    }
    final balance = ref.watch(balanceDataProvider).availableBalance;
    if (!balance.isFinite || balance <= 0) {
      return const SizedBox.shrink(key: Key('convert_max_absent'));
    }
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      key: const Key('convert_max'),
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        // Trim sub-pesewa dust that the display does not carry — the
        // field holds the same figure the balance line shows.
        final shown = balance.toStringAsFixed(2);
        controller.value = TextEditingValue(
          text: shown,
          selection: TextSelection.collapsed(offset: shown.length),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          'Max',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: colors.primary,
          ),
        ),
      ),
    );
  }
}

/// Amount entry with the money contract (numeric family, ≈/₵ glyph
/// source) and the DISPLAY-ONLY arithmetic guards. Rendered per the
/// reference: borderless (the card is the field's frame), set as the
/// card's BIG figure right of the asset pill. Kept as its own widget
/// so the From panel reads as a composition, not a monolith.
class _AmountField extends StatelessWidget {
  const _AmountField({required this.controller, required this.reversed});

  final TextEditingController controller;
  final bool reversed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TextField(
      key: const Key('convert_amount_field'),
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.right,
      inputFormatters: [
        // DOCUMENTED BOUND — 16 characters caps the field at
        // 9999999999999.99: sensible for a wallet, and the figure times
        // any realistic rate can never overflow a double. Programmatic
        // controller writes bypass formatters, which is why the
        // isFinite guards in the estimate widget are also enforced.
        LengthLimitingTextInputFormatter(16),
        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
      ],
      style: AzText.money(
        colors.onSurface,
        size: 26,
        weight: FontWeight.w800,
        tracking: 0,
      ),
      decoration: InputDecoration(
        hintText: reversed ? '0.00 GHS' : '0.00',
        hintStyle: AzText.money(
          colors.onSurfaceVariant.withValues(alpha: 0.5),
          size: 26,
          weight: FontWeight.w800,
          tracking: 0,
        ),
        isDense: true,
        // The global input theme fills fields; on the stage the figure
        // sits directly on the glass panel.
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      ),
    );
  }
}

// §D — TO PANEL: the estimated-receive side of the pair plus the truthful
// rate/freshness strip. All the honesty machinery of the old estimate
// card lives here, with its keys preserved:
// • the live FX rate, when usable, is shown ONLY as a NONBINDING
//   estimate — labeled as such, never as a quote or a settled value;
// • a rate that is missing, stale or contradictory renders the honest
//   unavailable state WITH its reason — never a stale number dressed
//   up as a quote;
// • the receive figure is arithmetic on the DISPLAYED rate (forward:
//   amount × rate GHS; reversed: amount ÷ rate USDC), never a quote,
//   never reserved, never settled;
// • no fees are shown because no fee contract exists — an invented
//   fee line would be a fabricated financial fact.
class _ToPanel extends StatelessWidget {
  const _ToPanel({
    required this.snapshot,
    required this.loading,
    required this.controller,
    required this.reversed,
  });

  final FxRateSnapshot? snapshot;
  final bool loading;
  final TextEditingController controller;
  final bool reversed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return _Panel(
      panelKey: const Key('convert_to_panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // REFERENCE FIDELITY — 'To' caption, asset pill left, and
          // the estimated-receive figure rendered as the card's BIG
          // figure on the right (the slot the reference's computed
          // amount occupies). Every estimate-state key is preserved.
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                'To',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 12),
              _AssetPill(
                code: reversed ? 'USDC' : 'GHS',
                textKey: const Key('convert_to_asset'),
                subLabel: reversed ? 'Settled currency' : 'Display currency',
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _ReceiveEstimate(
                    snapshot: snapshot,
                    loading: loading,
                    controller: controller,
                    reversed: reversed,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _rateStrip(context, colors),
        ],
      ),
    );
  }

  Widget _rateStrip(BuildContext context, ColorScheme colors) {
    if (loading) {
      return const SizedBox(
        key: Key('convert_estimate_loading'),
        height: 24,
        width: 24,
        child: AzTurning(size: 28),
      );
    }

    final snap = snapshot;
    // The verdict is evaluated against the CURRENT clock on every
    // build — combined with the staleness re-arm timer in the shell,
    // an observation that expires while the screen is open flips this
    // strip the moment its window lapses.
    if (snap == null || !snap.isUsableAt(kConvertNow())) {
      // Honest unavailable state: no rate, no estimate. The REASON is
      // disclosed so the user can tell a missing fact from a stale one.
      // Two-key contract (Workstream G tests): the wrapper carries the
      // unavailable verdict, the inner Text carries the REASON — so a
      // test can assert the disclosure without matching prose.
      return KeyedSubtree(
        key: const Key('convert_estimate_unavailable'),
        child: Text(
          'Live rate unavailable right now '
          '(${_unavailabilityReason(snap)}). Nothing is estimated and '
          'nothing is converted.',
          key: const Key('convert_estimate_unavailable_reason'),
          style: TextStyle(fontSize: 13, color: colors.onSurface),
        ),
      );
    }

    // RATE-SOURCE + FRESHNESS DISCLOSURE — the observation age derives
    // from the LAST EXTERNAL SYNC (the server's market observation), never
    // from `fetchedAt` (when this client merely received the response).
    final age = kConvertNow().difference(snap.lastExternalSync!);

    return Column(
      key: const Key('convert_estimate_live'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '1 USDC ≈ ${snap.ghsPerUsdc.toStringAsFixed(2)} GHS',
                key: const Key('convert_estimate_rate'),
                // MONEY CONTRACT (az_text): figures live in the numeric
                // family. This also carries the U+2248 (≈) and U+20B5 (₵)
                // glyphs the UI family does not ship.
                style: AzText.money(
                  colors.onSurface,
                  size: 16,
                  weight: FontWeight.w700,
                  tracking: 0,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Source: ${snap.source} — last market observation '
          '${_describeAge(age)} (fresh within '
          '${snap.rateFreshnessMaxAgeSeconds.round()}s)',
          key: const Key('convert_estimate_source_disclosure'),
          style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Text(
          'NONBINDING ESTIMATE — not a quote. Display only: no funds '
          'move, nothing is reserved, and this number is not a settled '
          'value.',
          key: const Key('convert_estimate_disclaimer'),
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
      ],
    );
  }

  /// Honest human phrasing of WHY the rate is unusable. Mirrors the exact
  /// checks of [FxRateSnapshot.isUsableAt] so the disclosed reason can
  /// never disagree with the verdict — including MISSING metadata (no
  /// observation time) and CONTRADICTORY metadata (server age vs ours).
  static String _unavailabilityReason(FxRateSnapshot? snap) {
    if (snap == null) return 'no rate data received yet';
    if (!snap.isCanonical) {
      return 'the server did not confirm this as canonical retail '
          'USDC/GHS metadata';
    }
    if (!snap.ghsPerUsdc.isFinite || snap.ghsPerUsdc <= 0) {
      return 'the rate figure is missing or not a positive number';
    }
    if (!snap.serverFresh) return 'the server freshness gate failed';
    if (snap.lastExternalSync == null) {
      return 'the last external market observation time is missing, so '
          'its age cannot be verified';
    }
    if (!snap.rateFreshnessMaxAgeSeconds.isFinite ||
        snap.rateFreshnessMaxAgeSeconds <= 0) {
      return 'the freshness window is missing or invalid';
    }
    // Float seconds — the exact precision of isUsableAt, so the
    // disclosed reason can never disagree with the verdict near a
    // window boundary (a 6.3s-old observation is NOT 'still fresh').
    final ageSeconds =
        kConvertNow().difference(snap.lastExternalSync!).inMilliseconds /
        1000.0;
    if (ageSeconds < -FxRateSnapshot.clockSkewAllowance.inSeconds) {
      return 'the observation timestamp contradicts the device clock '
          '(it claims to be in the future)';
    }
    if (ageSeconds > snap.rateFreshnessMaxAgeSeconds) {
      return 'the last market observation is older than the '
          '${_windowLabel(snap.rateFreshnessMaxAgeSeconds)} freshness '
          'window';
    }
    if (snap.serverAgeContradictsAt(kConvertNow())) {
      return 'the server\'s age observation contradicts ours';
    }
    return 'the rate metadata is incomplete';
  }

  /// The freshness window disclosed to the user, preserving fractional
  /// seconds: the verdict compares against the exact double, so a 6.6s
  /// window must not be disclosed as a rounded "7s" (or vice versa).
  static String _windowLabel(double seconds) {
    final whole = seconds.roundToDouble();
    return seconds == whole
        ? '${whole.toInt()}s'
        : '${seconds.toStringAsFixed(1)}s';
  }

  static String _describeAge(Duration age) {
    // CLOCK-SKEW EDGE — an observation timestamp a few seconds in the
    // future is tolerated by the model (within its skew allowance), so
    // the age can be NEGATIVE here. It is a fresh observation, never a
    // "-3s ago" disclosure.
    if (age <= Duration.zero) return 'just now';
    if (age.inSeconds < 60) return '${age.inSeconds}s ago';
    if (age.inMinutes < 60) return '${age.inMinutes} min ago';
    return '${age.inHours}h ago';
  }
}

/// The estimated-receive figure rendered as the To card's BIG figure.
/// Every honesty key is preserved verbatim:
/// • convert_amount_estimate / _too_large / _pending — the figure or
///   its honest absence (the strip owns the loading and unavailable
///   verdicts; with no usable rate there is NO figure to render);
/// • convert_amount_estimate_disclaimer — the nonbinding label rides
///   directly under the figure, right-aligned with it.
class _ReceiveEstimate extends StatelessWidget {
  const _ReceiveEstimate({
    required this.snapshot,
    required this.loading,
    required this.controller,
    required this.reversed,
  });

  final FxRateSnapshot? snapshot;
  final bool loading;
  final TextEditingController controller;
  final bool reversed;

  @override
  Widget build(BuildContext context) {
    final snap = snapshot;
    if (snap == null || !snap.isUsableAt(kConvertNow())) {
      return const SizedBox.shrink(key: Key('convert_estimate_figure_absent'));
    }
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => _build(context, snap, value.text),
    );
  }

  Widget _build(BuildContext context, FxRateSnapshot snap, String raw) {
    final colors = Theme.of(context).colorScheme;
    final rate = snap.ghsPerUsdc;
    final amount = double.tryParse(raw.trim());
    final amountEligible = amount != null && amount.isFinite && amount > 0;
    // FORWARD: USDC × rate → GHS. REVERSED: GHS ÷ rate → USDC (rate is
    // guaranteed positive by isUsableAt; the division can still overflow
    // only for absurd inputs, guarded below).
    final double? estimate = amountEligible
        ? (reversed ? amount / rate : amount * rate)
        : null;
    final estimateUsable = estimate != null && estimate.isFinite;
    // The honest non-numeric state fires for BOTH overflow paths: a
    // programmatic controller write that parses as non-finite (Infinity
    // parses > 0 — do NOT gate this on amountEligible, which requires
    // isFinite) and a finite amount whose product with the rate is not
    // finite.
    final amountTooLarge = !estimateUsable && amount != null && amount > 0;
    final toCode = reversed ? 'USDC' : 'GHS';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (estimateUsable)
          Text(
            '≈ ${reversed ? '' : 'GH₵ '}${estimate.toStringAsFixed(2)} $toCode',
            key: const Key('convert_amount_estimate'),
            semanticsLabel:
                'Nonbinding estimate, ${estimate.toStringAsFixed(2)} '
                '${reversed ? 'USDC' : 'cedis'}. Not a quote; nothing is '
                'converted.',
            // MONEY CONTRACT: the numeric family carries the ≈ and ₵
            // glyphs the UI family does not ship (see the rate line).
            style: AzText.money(
              colors.onSurface,
              size: 24,
              weight: FontWeight.w800,
              tracking: 0,
            ),
          )
        else if (amountTooLarge)
          const Text(
            'Amount is too large to estimate — enter a smaller figure.',
            textAlign: TextAlign.right,
            key: Key('convert_amount_estimate_too_large'),
            style: TextStyle(fontSize: 12),
          )
        else
          Text(
            'Enter an amount for a live estimate.',
            textAlign: TextAlign.right,
            key: const Key('convert_amount_estimate_pending'),
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
        if (estimateUsable)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'ESTIMATE ONLY — computed from the displayed rate. Not a '
              'quote, not reserved, nothing converts.',
              key: const Key('convert_amount_estimate_disclaimer'),
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _ExecutionGate extends StatelessWidget {
  const _ExecutionGate({required this.colors, required this.supported});

  final ColorScheme colors;
  final bool supported;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      panelKey: supported
          ? const Key('convert_execution_ready')
          : const Key('convert_execution_unavailable'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(HugeIconsStroke.informationCircle, size: 22, color: colors.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(
            supported
                ? 'Conversion is available. Review the server quote '
                      'before confirming.'
                : 'Converting between GHS and USDC balances isn\'t '
                      'available yet. Your money is safe — nothing can be '
                      'converted, moved or spent from this screen.',
            style: TextStyle(fontSize: 13, color: colors.onSurface),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              key: const Key('convert_cta'),
              // CAPABILITY GATE: while the backend has no conversion
              // contract the CTA is inert — onPressed is null, so no
              // handler runs, no provider is touched, no data mutates.
              // Never a no-op enabled callback: an enabled-looking
              // button that does nothing is a lie.
              onPressed: null,
              child: Text(
                supported ? 'Continue' : 'Unavailable',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.panelKey});

  final Key? panelKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // REFERENCE FIDELITY (Binance Convert) — the From/To pair render as
    // filled cards one step ABOVE the page surface (the reference's
    // #222933 on #181c22), not outlined boxes. The step is derived from
    // the theme (a 4% onSurface wash over the surface), so light and
    // dark both read correctly with zero hardcoded color.
    return Container(
      key: panelKey,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          colors.onSurface.withValues(alpha: 0.04),
          colors.surface,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: child,
    );
  }
}
