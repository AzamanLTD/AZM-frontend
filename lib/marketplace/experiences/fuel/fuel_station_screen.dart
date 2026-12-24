// =============================================================================
// FUEL: one station, from the forecourt to the receipt.
//
// A full screen, not a sheet. The upper tone carries the station's name and a
// painted dusk forecourt; the lower tone is the flow:
//
//   1  Pump     tap a pump on the forecourt seen from above
//   2  Fuel     pick the grade (price per litre) and set the amount on the dial
//   3  Pay      check the figures, then pay from the wallet
//      Pouring  the gauge waits for the station, then pours once it confirms
//      Receipt  built only from the server's answer
//
// Nothing shows as done before the server says so: while the call is out the
// gauge only waits; the litres count up and the receipt appears after the
// station has confirmed. A refusal returns to step 3 with the server's words
// and nothing is charged. Full, Lite and Still follow the tier the dive chose
// (reduced motion gives Still). Unknown values read "—".
//
// Reference notes (what the best pay-at-pump and charging apps share): one
// dominant live number, one primary action pinned in thumb reach, the physical
// thing (pump, car) shown rather than described, and a quiet confirmation.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/router/back_aware_route.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_art.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_clock.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_dial.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_forecourt.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_models.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_pour.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_pump_art.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_receipt.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/visual/az_tier.dart';

enum FuelStep { pump, fill, review, paying, receipt }

/// The lower tone: the fuel colour, deepened.
const Color kFuelLower = Color(0xFF9A5A00);

/// The lower tone's top and bottom: a deep amber that keeps white text above
/// 4.5:1 everywhere.
const Color kFuelLowerTop = Color(0xFFB26A00);
const Color kFuelLowerBottom = Color(0xFF7E4A00);

const List<double> _quick = [50, 100, 200, 300, 500];

List<FuelPylonRow> fuelPylon(FuelStation s) => [
  for (final g in s.grades.take(3))
    (
      label: g.label.isEmpty ? '' : g.label[0],
      price: g.pricePerLitre == null
          ? '—'
          : g.pricePerLitre!.toStringAsFixed(2),
      color: g.color,
    ),
];

/// Opens the station as a full screen.
Future<void> openFuelStation(
  BuildContext context, {
  required FuelStation station,
  required double? walletGhs,
  required bool isDark,
  required AzTier tier,
}) {
  return Navigator.of(context).push<void>(
    AzPageRoute<void>(
      transitionDuration: AzMotion.duration(
        context,
        const Duration(milliseconds: 360),
      ),
      reverseTransitionDuration: AzMotion.duration(
        context,
        const Duration(milliseconds: 260),
      ),
      pageBuilder: (_, _, _) => FuelStationScreen(
        station: station,
        walletGhs: walletGhs,
        isDark: isDark,
        tier: tier,
      ),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .04),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    ),
  );
}

class FuelStationScreen extends ConsumerStatefulWidget {
  const FuelStationScreen({
    super.key,
    required this.station,
    required this.walletGhs,
    required this.isDark,
    required this.tier,
  });

  final FuelStation station;

  /// The wallet in cedi as the server last said, or null when unknown.
  final double? walletGhs;
  final bool isDark;
  final AzTier tier;

  @override
  ConsumerState<FuelStationScreen> createState() => _FuelStationScreenState();
}

class _FuelStationScreenState extends ConsumerState<FuelStationScreen>
    with SingleTickerProviderStateMixin {
  FuelStep _step = FuelStep.pump;
  int? _pump;
  late String _grade = widget.station.grades.isEmpty
      ? ''
      : widget.station.grades.first.code;
  double _amount = 100;
  double? _wallet;
  String? _error;
  bool _waiting = false;
  bool _unconfirmed = false;

  void _paymentUnknown() {
    if (!mounted) return;
    setState(() {
      _step = FuelStep.review;
      _waiting = false;
      _unconfirmed = true;
      _error = 'Payment unconfirmed. Check your wallet before paying again.';
    });
  }

  FuelReceipt? _receipt;
  String _receiptGrade = '';
  late final AnimationController _pour = AnimationController(vsync: this);

  FuelStation get _s => widget.station;
  FuelGrade? get _g => _s.grade(_grade);
  double? get _litres => fuelLitres(_amount, _g?.pricePerLitre);
  Color get _gradeColor => _g?.color ?? Colors.white;

  /// True when the known wallet cannot cover the amount.
  bool get _short => _wallet != null && _amount > _wallet!;

  @override
  void initState() {
    super.initState();
    _wallet = widget.walletGhs;
  }

  @override
  void dispose() {
    _pour.dispose();
    super.dispose();
  }

  // ── Steps ───────────────────────────────────────────────────────────────
  void _go(FuelStep s) => setState(() {
    _step = s;
    _error = null;
  });

  void _back() {
    if (_unconfirmed) {
      Navigator.of(context).maybePop();
      return;
    }
    switch (_step) {
      case FuelStep.fill:
        _go(FuelStep.pump);
      case FuelStep.review:
        _go(FuelStep.fill);
      case FuelStep.pump:
      case FuelStep.receipt:
        Navigator.of(context).maybePop();
      case FuelStep.paying:
        break;
    }
  }

  Future<void> _pay() async {
    final pump = _pump;
    if (_step != FuelStep.review ||
        _unconfirmed ||
        pump == null ||
        _grade.isEmpty) {
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _step = FuelStep.paying;
      _waiting = true;
      _error = null;
    });
    try {
      final res = await ref.read(apiClientProvider).post('/demo/fuel/pay', {
        'stationId': _s.id,
        'pump': pump,
        'fuel': _grade,
        'amountGhs': _amount.toStringAsFixed(2),
      });
      final r = FuelReceipt.fromJson(
        (jsonDecode(res.body)['receipt'] as Map).cast<String, dynamic>(),
      );
      if (!mounted) return;
      if (r.reference.isEmpty ||
          r.reference == '—' ||
          r.pump != pump ||
          r.station != _s.name ||
          r.fuel != _grade ||
          r.amountGhs != _amount ||
          r.pricePerLitre != _g?.pricePerLitre) {
        _paymentUnknown();
        return;
      }
      // The animation illustrates a purchased quantity, never a meter reading.
      setState(() {
        _receipt = r;
        _receiptGrade = _g?.label ?? '—';
        _waiting = false;
        _wallet = r.walletGhs ?? _wallet;
      });
      final dur = AzMotion.duration(
        context,
        const Duration(milliseconds: 2600),
      );
      if (dur == Duration.zero) {
        _pour.value = 1;
      } else {
        _pour.value = 0;
        await _pour.animateTo(1, duration: dur, curve: Curves.easeInOutCubic);
      }
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      await Future<void>.delayed(
        AzMotion.duration(context, const Duration(milliseconds: 380)),
      );
      if (mounted) _go(FuelStep.receipt);
    } on ApiException catch (e) {
      if (e.statusCode < 400 || e.statusCode >= 500 || e.statusCode == 408) {
        _paymentUnknown();
        return;
      }
      if (mounted) {
        setState(() {
          _step = FuelStep.review;
          _waiting = false;
          _error = e.message;
        });
      }
    } catch (_) {
      _paymentUnknown();
    }
  }

  void _fillAgain() {
    _pour.value = 0;
    setState(() {
      _step = FuelStep.pump;
      _pump = null;
      _receipt = null;
      _error = null;
    });
  }

  // ── Build ───────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final upper = widget.isDark ? const Color(0xFF0B0D12) : Colors.white;
    final ink = widget.isDark ? Colors.white : const Color(0xFF14171F);
    final canExit =
        _step == FuelStep.pump || _step == FuelStep.receipt || _unconfirmed;
    return PopScope(
      canPop: canExit,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !canExit) _back();
      },
      child: Scaffold(
        key: const ValueKey('fuel-station'),
        backgroundColor: kFuelLower,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [kFuelLowerTop, kFuelLowerBottom],
            ),
          ),
          child: FuelClockHost(
            tier: widget.tier,
            builder: (context, clock) => Column(
              children: [
                _header(upper, ink, clock),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: AzMotion.duration(
                      context,
                      const Duration(milliseconds: 260),
                    ),
                    switchInCurve: Curves.easeOutCubic,
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(
                          begin: const Offset(.05, 0),
                          end: Offset.zero,
                        ).animate(a),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(_step),
                      child: _body(clock),
                    ),
                  ),
                ),
                _bar(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(Color upper, Color ink, ValueListenable<double>? clock) {
    final tall = _step == FuelStep.pump;
    final sceneH = switch (_step) {
      FuelStep.pump => 172.0,
      FuelStep.receipt => 0.0,
      _ => 0.0,
    };
    final idx = switch (_step) {
      FuelStep.pump => 0,
      FuelStep.fill => 1,
      FuelStep.review => 2,
      _ => 3,
    };
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
      child: ColoredBox(
        color: upper,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 16, 0),
                child: Row(
                  children: [
                    Semantics(
                      button: true,
                      label: _step == FuelStep.receipt ? 'Close' : 'Back',
                      child: IconButton(
                        key: const ValueKey('fuel-back'),
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: _step == FuelStep.paying ? null : _back,
                        icon: Icon(
                          _step == FuelStep.receipt
                              ? HugeIconsStroke.cancel01
                              : HugeIconsStroke.arrowLeft01,
                          color: ink,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.3,
                            ),
                          ),
                          Text(
                            _pump != null && !tall
                                ? 'Pump $_pump · ${_s.area}'
                                : '${_s.area} · ${_s.hours}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tall ? ink.withValues(alpha: .72) : ink,
                              fontSize: tall ? 13 : 16,
                              fontWeight: tall
                                  ? FontWeight.w400
                                  : FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: AzMotion.duration(
                  context,
                  const Duration(milliseconds: 280),
                ),
                curve: Curves.easeOutCubic,
                height: sceneH,
                margin: EdgeInsets.fromLTRB(16, sceneH == 0 ? 0 : 8, 16, 0),
                clipBehavior: Clip.antiAlias,
                decoration: ShapeDecoration(
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(tall ? 28 : 20),
                  ),
                ),
                child: sceneH == 0
                    ? null
                    : OverflowBox(
                        alignment: Alignment.bottomCenter,
                        minHeight: 0,
                        maxHeight: 172,
                        child: SizedBox(
                          height: 172,
                          width: double.infinity,
                          child: Semantics(
                            image: true,
                            label: '${_s.name} forecourt at dusk',
                            child: FuelDuskScene(
                              accent: _s.accent,
                              clock: clock,
                              pylon: fuelPylon(_s),
                            ),
                          ),
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
                child: Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: _StepBar(
                          label: const ['Pump', 'Fuel', 'Pay'][i],
                          done: i < idx,
                          current: i == idx,
                          ink: ink,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(ValueListenable<double>? clock) => switch (_step) {
    FuelStep.pump => _pumpStep(clock),
    FuelStep.fill => _fillStep(),
    FuelStep.review => _reviewStep(clock),
    FuelStep.paying => _payingStep(clock),
    FuelStep.receipt => _receiptStep(),
  };

  // ── 1 Pump ──────────────────────────────────────────────────────────────
  Widget _pumpStep(ValueListenable<double>? clock) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
    children: [
      const _Heading(
        'Pick your pump',
        'Match the number on your pump. GH₵ per litre.',
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          for (var i = 0; i < _s.grades.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _PriceTag(grade: _s.grades[i])),
          ],
        ],
      ),
      const SizedBox(height: 14),
      FuelForecourt(
        station: _s,
        selected: _pump,
        clock: clock,
        onPick: (n) {
          HapticFeedback.selectionClick();
          setState(() => _pump = n);
        },
        onBusyTap: () => HapticFeedback.lightImpact(),
      ),
      const SizedBox(height: 14),
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 18,
        runSpacing: 6,
        children: [
          const _Dot(kFuelFree, 'Free'),
          const _Dot(kFuelBusy, 'In use'),
          Text(
            _s.pumpsText,
            style: TextStyle(
              color: Colors.white.withValues(alpha: .75),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ],
  );

  // ── 2 Fuel ──────────────────────────────────────────────────────────────
  Widget _fillStep() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
    children: [
      if (_s.grades.isEmpty)
        const _Note('Prices per litre: —')
      else
        Row(
          children: [
            for (var i = 0; i < _s.grades.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: _GradeCard(
                  grade: _s.grades[i],
                  selected: _s.grades[i].code == _grade,
                  litres: fuelLitres(_amount, _s.grades[i].pricePerLitre),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _grade = _s.grades[i].code);
                  },
                ),
              ),
            ],
          ],
        ),
      const SizedBox(height: 12),
      Stack(
        alignment: Alignment.bottomCenter,
        children: [
          FuelAmountDial(
            value: _amount,
            min: kFuelMinFillGhs,
            max: kFuelMaxFillGhs,
            step: 5,
            color: _gradeColor,
            litresText: fuelLitresText(_litres),
            onChanged: (v) => setState(() => _amount = v),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _RoundStep(
                  icon: HugeIconsStroke.minusSign,
                  label: 'GH₵ 10 less',
                  onTap: () => setState(
                    () => _amount = (_amount - 10).clamp(
                      kFuelMinFillGhs,
                      kFuelMaxFillGhs,
                    ),
                  ),
                ),
                const SizedBox(width: 26),
                _RoundStep(
                  icon: HugeIconsStroke.add01,
                  label: 'GH₵ 10 more',
                  onTap: () => setState(
                    () => _amount = (_amount + 10).clamp(
                      kFuelMinFillGhs,
                      kFuelMaxFillGhs,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          for (var i = 0; i < _quick.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: _QuickChip(
                label: AzMoney.amount(_quick[i], decimals: 0),
                selected: _amount == _quick[i],
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _amount = _quick[i]);
                },
              ),
            ),
          ],
        ],
      ),
      const SizedBox(height: 12),
      _WalletLine(wallet: _wallet, short: _short),
    ],
  );

  // ── 3 Pay ───────────────────────────────────────────────────────────────
  Widget _reviewStep(ValueListenable<double>? clock) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          FuelPumpArt(
            key: const ValueKey('fuel-pump-art'),
            accent: _s.accent,
            nozzle: _gradeColor,
            clock: clock,
            number: _pump,
            amountText: AzMoney.ghs(_amount, decimals: 0),
            litresText: fuelLitresText(_litres),
            height: 132,
          ),
          const SizedBox(width: 16),
          const Expanded(
            child: _Heading(
              'Check and pay',
              'Your wallet pays the station directly.',
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: ShapeDecoration(
          color: Colors.black.withValues(alpha: .22),
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
        child: Column(
          children: [
            _SumRow('Station', _s.name),
            _SumRow('Pump', _pump == null ? '—' : '$_pump'),
            _SumRow('Fuel', _g?.label ?? '—'),
            _SumRow('Price per litre', _g?.priceText ?? '—'),
            _SumRow('Litres (estimate)', fuelLitresText(_litres)),
            Divider(color: Colors.white.withValues(alpha: .18), height: 26),
            _SumRow('You pay', AzMoney.ghs(_amount), big: true),
            const SizedBox(height: 4),
            _SumRow(
              'Wallet now',
              _wallet == null ? '—' : AzMoney.ghs(_wallet!),
            ),
            _SumRow(
              'Wallet after',
              _wallet == null ? '—' : AzMoney.ghs(_wallet! - _amount),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (_error != null)
        Container(
          key: const ValueKey('fuel-error'),
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(
            color: const Color(0xFF5A1620),
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                HugeIconsStroke.alert02,
                color: Color(0xFFFFB4BC),
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                ),
              ),
            ],
          ),
        )
      else
        const _Note('Check the number on the pump before paying.'),
    ],
  );

  // ── Pouring ─────────────────────────────────────────────────────────────
  Widget _payingStep(ValueListenable<double>? clock) {
    final r = _receipt;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: AnimatedBuilder(
          animation: _pour,
          builder: (context, _) {
            final p = _waiting ? null : _pour.value;
            final litres = (r?.litres ?? 0) * (p ?? 0);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FuelPumpArt(
                      accent: _s.accent,
                      nozzle: _gradeColor,
                      clock: clock,
                      number: _pump,
                      amountText: _waiting || r?.amountGhs == null
                          ? '—'
                          : AzMoney.ghs(r!.amountGhs! * (p ?? 0), decimals: 0),
                      litresText: _waiting ? '—' : fuelLitresText(litres),
                      running: !_waiting,
                      height: 196,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Semantics(
                        liveRegion: true,
                        label: _waiting
                            ? 'Confirming with the station'
                            : 'Estimated quantity, ${litres.toStringAsFixed(2)} litres',
                        child: FuelPourGauge(
                          key: const ValueKey('fuel-gauge'),
                          progress: p,
                          color: _gradeColor,
                          clock: clock,
                          size: 214,
                          centre: ExcludeSemantics(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _waiting ? '—' : litres.toStringAsFixed(2),
                                  key: const ValueKey('fuel-gauge-litres'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 50,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -1.5,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                Text(
                                  'litres',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: .8),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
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
                const SizedBox(height: 22),
                Text(
                  _waiting || r?.amountGhs == null
                      ? '—'
                      : AzMoney.ghs(r!.amountGhs! * (p ?? 0)),
                  key: const ValueKey('fuel-pour-cost'),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .9),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  _waiting
                      ? 'Confirming with the station…'
                      : 'Payment confirmed',
                  key: const ValueKey('fuel-pour-status'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _waiting
                      ? 'Nothing is taken until the station says yes.'
                      : 'Pump ${_pump ?? '—'} · Estimated quantity.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .78),
                    fontSize: 14,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ── Receipt ─────────────────────────────────────────────────────────────
  Widget _receiptStep() {
    final r = _receipt;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      children: [
        if (r != null)
          FuelReceiptCard(
            receipt: r,
            accent: _s.accent,
            gradeLabel: _receiptGrade,
          )
        else
          const _Note('Receipt: —'),
      ],
    );
  }

  // ── Bottom bar ──────────────────────────────────────────────────────────
  Widget _bar() {
    if (_step == FuelStep.paying) return const SizedBox.shrink();
    final (
      String label,
      VoidCallback? onTap,
      String? secondary,
    ) = switch (_step) {
      FuelStep.pump => (
        _pump == null ? 'Choose a pump' : 'Continue with pump $_pump',
        _pump == null ? null : () => _go(FuelStep.fill),
        null,
      ),
      FuelStep.fill => (
        _g == null ? 'Fuel: —' : 'Review ${AzMoney.ghs(_amount)}',
        _g?.pricePerLitre == null || _short ? null : () => _go(FuelStep.review),
        null,
      ),
      FuelStep.review when _unconfirmed => (
        'Close',
        () => Navigator.of(context).maybePop(),
        null,
      ),
      FuelStep.review => (
        'Pay ${AzMoney.ghs(_amount)} from wallet',
        _short ? null : _pay,
        null,
      ),
      FuelStep.receipt => (
        'Done',
        () => Navigator.of(context).maybePop(),
        'Fill again',
      ),
      FuelStep.paying => ('', null, null),
    };
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            if (secondary != null) ...[
              Expanded(
                child: _Cta(
                  key: const ValueKey('fuel-again'),
                  label: secondary,
                  onTap: _fillAgain,
                  filled: false,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: _Cta(
                key: const ValueKey('fuel-cta'),
                label: label,
                onTap: onTap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// Small parts
// ═════════════════════════════════════════════════════════════════════════

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.sub);
  final String title;
  final String sub;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 26,
          fontWeight: FontWeight.w700,
          letterSpacing: -.7,
          height: 1.1,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        sub,
        style: TextStyle(
          color: Colors.white.withValues(alpha: .78),
          fontSize: 14.5,
        ),
      ),
    ],
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: Colors.white.withValues(alpha: .75),
      fontSize: 13.5,
    ),
  );
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, this.label);
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(
        label,
        style: TextStyle(
          color: Colors.white.withValues(alpha: .85),
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _StepBar extends StatelessWidget {
  const _StepBar({
    required this.label,
    required this.done,
    required this.current,
    required this.ink,
  });
  final String label;
  final bool done;
  final bool current;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final on = done || current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedContainer(
          duration: AzMotion.duration(
            context,
            const Duration(milliseconds: 240),
          ),
          height: 4,
          decoration: ShapeDecoration(
            color: on ? kFuelLower : ink.withValues(alpha: .14),
            shape: const StadiumBorder(),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            color: on ? ink : ink.withValues(alpha: .5),
            fontSize: 12,
            fontWeight: current ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _GradeCard extends StatelessWidget {
  const _GradeCard({
    required this.grade,
    required this.selected,
    required this.litres,
    required this.onTap,
  });
  final FuelGrade grade;
  final bool selected;
  final double? litres;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dur = AzMotion.duration(context, const Duration(milliseconds: 200));
    final fg = selected ? const Color(0xFF14171F) : Colors.white;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${grade.label}, ${grade.priceText} per litre, ${fuelLitresText(litres)}',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        key: ValueKey('fuel-grade-${grade.code}'),
        onTap: onTap,
        child: AnimatedContainer(
          duration: dur,
          constraints: const BoxConstraints(minHeight: 96),
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(
            color: selected
                ? Colors.white
                : Colors.black.withValues(alpha: .22),
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: BorderSide(
                color: selected
                    ? grade.color
                    : Colors.white.withValues(alpha: .14),
                width: selected ? 3 : 1,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: grade.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      grade.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  grade.priceText,
                  maxLines: 1,
                  style: TextStyle(
                    color: fg,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Text(
                'per litre',
                style: TextStyle(color: fg.withValues(alpha: .6), fontSize: 12),
              ),
              const SizedBox(height: 6),
              Text(
                fuelLitresText(litres),
                style: TextStyle(
                  color: fg.withValues(alpha: .85),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundStep extends StatelessWidget {
  const _RoundStep({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        width: 48,
        height: 48,
        decoration: ShapeDecoration(
          color: Colors.white.withValues(alpha: .16),
          shape: const CircleBorder(),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
    ),
  );
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: 'GH₵ $label',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      key: ValueKey('fuel-quick-$label'),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: ShapeDecoration(
          color: selected ? Colors.white : Colors.white.withValues(alpha: .14),
          shape: const StadiumBorder(),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF14171F) : Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

class _WalletLine extends StatelessWidget {
  const _WalletLine({required this.wallet, required this.short});
  final double? wallet;
  final bool short;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: ShapeDecoration(
      color: short
          ? const Color(0xFF5A1620)
          : Colors.black.withValues(alpha: .22),
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    child: Row(
      children: [
        const Icon(HugeIconsStroke.wallet01, color: Colors.white, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            short ? 'Not enough in your wallet' : 'Pay from wallet',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          wallet == null ? '—' : AzMoney.ghs(wallet!),
          key: const ValueKey('fuel-wallet'),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

class _SumRow extends StatelessWidget {
  const _SumRow(this.k, this.v, {this.big = false});
  final String k;
  final String v;
  final bool big;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Text(
          k,
          style: TextStyle(
            color: Colors.white.withValues(alpha: big ? 1 : .72),
            fontSize: big ? 16 : 14,
            fontWeight: big ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            v,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontSize: big ? 24 : 14.5,
              fontWeight: FontWeight.w700,
              letterSpacing: big ? -.6 : 0,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

class _Cta extends StatelessWidget {
  const _Cta({
    super.key,
    required this.label,
    required this.onTap,
    this.filled = true,
  });
  final String label;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: AzMotion.duration(
            context,
            const Duration(milliseconds: 180),
          ),
          height: 56,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: ShapeDecoration(
            color: filled
                ? (enabled ? Colors.white : Colors.white.withValues(alpha: .28))
                : Colors.white.withValues(alpha: .16),
            shape: const StadiumBorder(),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: filled
                  ? (enabled
                        ? const Color(0xFF14171F)
                        : Colors.white.withValues(alpha: .7))
                  : Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _PriceTag extends StatelessWidget {
  const _PriceTag({required this.grade});
  final FuelGrade grade;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: ShapeDecoration(
      color: Colors.black.withValues(alpha: .24),
      shape: const StadiumBorder(),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: grade.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${grade.label}  ${grade.pricePerLitre == null ? '—' : grade.pricePerLitre!.toStringAsFixed(2)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    ),
  );
}
