// lib/work/fuel/work_fuel_tab.dart
// =============================================================================
// PUMPS (Work mode, Fuel): my pumps, a customer's pump request, a walk-in
// sale and closing the shift with meter readings. Approved mock: 05-fuel.png,
// screens 1 to 4. These follow a PROPOSED contract (see fuel_data.dart).
//
// The backend has no fuel permission and refuses to store one it does not know
// (services/businessOS/employeeService.js), so a real workplace never grants
// fuel.pumps.attend or fuel.shifts.manage. It gets FuelStationSection, the
// station details the server does have. The pump views open only for a fuel
// right granted by name: the demo's, or a future server's.
//
// Benchmarks: Shell Pay at pump (the customer picks the pump number, the
// attendant confirms), TotalEnergies Mobility Pay, Tingg payment request to a
// phone number, Square POS keypad and end-of-day drawer reconcile, Gilbarco
// style wetstock readings.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/fuel/fuel_data.dart';
import 'package:azaman/work/fuel/fuel_station_section.dart';
import 'package:azaman/work/shop/shop_data.dart' show ghsText;
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';

enum FuelView { pumps, walkin, shift, station }

/// Pump work, only for rights granted by name. "Every right" ('*') does not
/// count: it says nothing about what the server can do.
List<FuelView> _pumpViewsFor(StaffAccess a) => [
  if (a.permissions.contains('fuel.pumps.attend')) ...[
    FuelView.pumps,
    FuelView.walkin,
  ],
  if (a.permissions.contains('fuel.shifts.manage')) FuelView.shift,
];

/// The views this member's rights open. Without pump rights, a member who runs
/// the stations gets their details. [WorkFuelSection] itself shows the details
/// to anyone, because the server publishes them.
List<FuelView> fuelViewsFor(StaffAccess a) {
  final pumps = _pumpViewsFor(a);
  if (pumps.isNotEmpty) return pumps;
  return [if (a.can('locations.manage')) FuelView.station];
}

final _phoneRe = RegExp(r'^0\d{9}$');

Widget _busy() =>
    const Padding(padding: EdgeInsets.all(32), child: AzLoadingRows(rows: 3));

Widget _problem(String key, Object e, String fallback) => WorkNote(
  key: ValueKey(key),
  kind: WorkNoteKind.warning,
  icon: HugeIconsStroke.alert02,
  text: fuelErrorText(e, fallback: fallback),
);

class WorkFuelSection extends StatelessWidget {
  const WorkFuelSection({
    super.key,
    required this.access,
    required this.tone,
    this.poll = const Duration(seconds: 2),
  });
  final StaffAccess access;
  final WorkTone tone;
  final Duration poll;

  @override
  Widget build(BuildContext context) {
    // Keyed by workplace and rights: nothing carries over when either changes.
    final store = access.business.id;
    final views = _pumpViewsFor(access);
    if (views.isEmpty) {
      return FuelStationSection(
        key: ValueKey('fuel-station-$store'),
        access: access,
        tone: tone,
      );
    }
    return _PumpSection(
      key: ValueKey('fuel-pumps-$store-${views.length}'),
      views: views,
      tone: tone,
      poll: poll,
    );
  }
}

class _PumpSection extends ConsumerStatefulWidget {
  const _PumpSection({
    super.key,
    required this.views,
    required this.tone,
    required this.poll,
  });

  /// Pump views only, never [FuelView.station], and never empty.
  final List<FuelView> views;
  final WorkTone tone;
  final Duration poll;

  @override
  ConsumerState<_PumpSection> createState() => _PumpSectionState();
}

class _PumpSectionState extends ConsumerState<_PumpSection> {
  late FuelView _view = widget.views.first;

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final views = widget.views;
    final station = ref.watch(fuelStationProvider);
    final asking = station.valueOrNull?.asking ?? 0;

    Widget seg(FuelView v, String label) => Expanded(
      child: GestureDetector(
        key: ValueKey('fuel-view-${v.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _view = v),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _view == v ? widget.tone.seed : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: _view == v ? Colors.white : colors.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
            ),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (views.length > 1)
          Container(
            padding: const EdgeInsets.all(4),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                for (final v in views)
                  seg(v, switch (v) {
                    FuelView.pumps => asking > 0 ? 'Pumps $asking' : 'Pumps',
                    FuelView.walkin => 'Walk-in',
                    FuelView.shift => 'Close shift',
                    FuelView.station => 'Station',
                  }),
              ],
            ),
          ),
        station.when(
          loading: _busy,
          error: (e, _) => Column(
            children: [
              _problem('fuel-problem', e, 'The station did not load.'),
              const SizedBox(height: 12),
              WorkButton(
                label: 'Try again',
                kind: WorkButtonKind.quiet,
                onTap: () => ref.invalidate(fuelStationProvider),
              ),
            ],
          ),
          data: (st) => switch (_view) {
            FuelView.pumps => _PumpsView(
              st: st,
              tone: widget.tone,
              poll: widget.poll,
            ),
            FuelView.walkin => _WalkInView(
              st: st,
              tone: widget.tone,
              poll: widget.poll,
            ),
            FuelView.shift => _ShiftView(tone: widget.tone, poll: widget.poll),
            FuelView.station => const SizedBox.shrink(),
          },
        ),
      ],
    );
  }
}

// ── 1. My pumps ─────────────────────────────────────────────────────────────

class _PumpsView extends ConsumerWidget {
  const _PumpsView({required this.st, required this.tone, required this.poll});
  final FuelStation st;
  final WorkTone tone;
  final Duration poll;

  ({String text, Color bg, Color fg}) _pill(String s) => switch (s) {
    'ASKING' => (
      text: 'Customer asking',
      bg: const Color(0xFFFFE9B8),
      fg: const Color(0xFF8A5A00),
    ),
    'PUMPING' => (
      text: 'Pumping',
      bg: const Color(0xFFE5F5EC),
      fg: const Color(0xFF1A7A48),
    ),
    'NOT_MINE' => (
      text: 'Not mine',
      bg: const Color(0xFFEAEFF7),
      fg: const Color(0xFF3B4B66),
    ),
    _ => (
      text: 'Idle',
      bg: const Color(0xFFEAEFF7),
      fg: const Color(0xFF3B4B66),
    ),
  };

  String _sub(FuelPump p) {
    switch (p.state) {
      case 'ASKING':
        return '${p.customer ?? '—'} · ${p.amount == null ? '—' : ghsText(p.amount)} · waiting for you';
      case 'PUMPING':
        return '${p.customer ?? '—'} · preset GH₵ ${p.preset ?? '—'}';
      case 'NOT_MINE':
        return 'Assigned to ${p.attendant ?? '—'}';
      default:
        return p.lastSale == null ? 'No sale yet' : 'Last sale ${p.lastSale}';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Price now (set by manager)',
          style: TextStyle(color: tone.seed, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final g in const ['PETROL', 'DIESEL', 'PREMIUM'])
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      priceText(st.prices[g]),
                      key: ValueKey('price-$g'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      gradeName(g),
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
        const SizedBox(height: 14),
        for (final p in st.pumps) _pumpCard(context, ref, p, colors),
        Text(
          'Prices are in cedi per litre. A grade with no price set shows “—” and cannot be sold.',
          style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
        ),
      ],
    );
  }

  Widget _pumpCard(
    BuildContext context,
    WidgetRef ref,
    FuelPump p,
    dynamic colors,
  ) {
    final pill = _pill(p.state);
    final asking = p.state == 'ASKING';
    return GestureDetector(
      key: ValueKey('pump-${p.n}'),
      onTap: asking && p.requestId != null
          ? () async {
              await showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => _RequestSheet(
                  requestId: p.requestId!,
                  tone: tone,
                  poll: poll,
                ),
              );
              ref.invalidate(fuelStationProvider);
            }
          : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: ShapeDecoration(
          color: colors.surface as Color,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(40),
            side: BorderSide(
              color: asking ? tone.seed : colors.border as Color,
              width: asking ? 2 : 1,
            ),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: tone.seed.withValues(alpha: 0.14),
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Text(
                '${p.n}',
                style: TextStyle(
                  color: tone.seed,
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pump ${p.n} · ${gradeName(p.grade)}',
                    style: TextStyle(
                      color: colors.textPrimary as Color,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _sub(p),
                    key: ValueKey('pump-sub-${p.n}'),
                    style: TextStyle(
                      color: colors.textSecondary as Color,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              key: ValueKey('pump-pill-${p.n}'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: pill.bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                pill.text,
                style: TextStyle(
                  color: pill.fg,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── 2. Customer pump request ────────────────────────────────────────────────

class _RequestSheet extends ConsumerStatefulWidget {
  const _RequestSheet({
    required this.requestId,
    required this.tone,
    required this.poll,
  });
  final String requestId;
  final WorkTone tone;
  final Duration poll;

  @override
  ConsumerState<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends ConsumerState<_RequestSheet> {
  PumpRequest? _req;
  Object? _loadError;
  bool _working = false;
  String? _problemText;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(widget.poll, (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await ref.read(fuelServiceProvider).request(widget.requestId);
      if (mounted) {
        setState(() {
          _req = r;
          _loadError = null;
        });
      }
    } catch (e) {
      if (mounted && _req == null) setState(() => _loadError = e);
    }
  }

  Future<void> _act(Future<void> Function() run) async {
    setState(() {
      _working = true;
      _problemText = null;
    });
    try {
      await run();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _working = false;
          _problemText = fuelErrorText(e);
        });
        _load();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final r = _req;
    final tone = widget.tone;
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        18,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Request from the customer app',
                style: TextStyle(color: tone.seed, fontWeight: FontWeight.w700),
              ),
              if (r == null)
                _loadError != null
                    ? Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: _problem(
                          'request-problem',
                          _loadError!,
                          'The request did not load.',
                        ),
                      )
                    : _busy()
              else ...[
                Text(
                  'Pump ${r.pump} · ${gradeName(r.grade)}',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: tone.seed.withValues(alpha: 0.16),
                        shape: ContinuousRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      child: Text(
                        r.customer
                            .split(' ')
                            .map((w) => w.isEmpty ? '' : w[0])
                            .take(2)
                            .join(),
                        style: TextStyle(
                          color: tone.seed,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.customer,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            r.vehicle,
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
                const SizedBox(height: 12),
                _row(colors, 'Amount chosen', ghsText(r.amount), 'req-amount'),
                _row(colors, 'Price per litre', ghsText(r.price), 'req-price'),
                _row(colors, 'About', '${r.litres ?? '—'} L', 'req-litres'),
                _row(
                  colors,
                  'Paid with',
                  r.paid ? 'MoMo, confirmed' : 'MoMo prompt sent',
                  'req-method',
                ),
                const SizedBox(height: 10),
                if (r.paid)
                  WorkNote(
                    key: const ValueKey('req-paid'),
                    kind: WorkNoteKind.confirmed,
                    icon: HugeIconsStroke.checkmarkCircle02,
                    text:
                        'Paid ${ghsText(r.amount)} · set pump ${r.pump} to preset',
                  )
                else
                  const WorkNote(
                    key: ValueKey('req-waiting'),
                    kind: WorkNoteKind.pending,
                    icon: HugeIconsStroke.clock01,
                    text: 'Payment not confirmed. Do not start the pump yet.',
                  ),
                if (_problemText != null) ...[
                  const SizedBox(height: 10),
                  WorkNote(
                    key: const ValueKey('req-problem'),
                    kind: WorkNoteKind.warning,
                    icon: HugeIconsStroke.alert02,
                    text: _problemText!,
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: WorkButton(
                        key: const ValueKey('req-decline'),
                        label: 'Decline',
                        kind: WorkButtonKind.quiet,
                        onTap: _working
                            ? null
                            : () => _act(
                                () =>
                                    ref.read(fuelServiceProvider).decline(r.id),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: WorkButton(
                        key: const ValueKey('req-authorise'),
                        label: 'Authorise pump',
                        tone: tone,
                        onTap: (!r.paid || _working)
                            ? null
                            : () => _act(
                                () => ref
                                    .read(fuelServiceProvider)
                                    .authorise(r.id),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(dynamic colors, String l, String v, String k) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            l,
            style: TextStyle(color: colors.textSecondary as Color),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            v,
            key: ValueKey(k),
            textAlign: TextAlign.end,
            style: TextStyle(
              color: colors.textPrimary as Color,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );
}

// ── 3. Walk-in sale ─────────────────────────────────────────────────────────

class _WalkInView extends ConsumerStatefulWidget {
  const _WalkInView({required this.st, required this.tone, required this.poll});
  final FuelStation st;
  final WorkTone tone;
  final Duration poll;

  @override
  ConsumerState<_WalkInView> createState() => _WalkInViewState();
}

class _WalkInViewState extends ConsumerState<_WalkInView> {
  int? _pump;
  String _grade = 'PETROL';
  String _amount = '';
  bool _askPhone = false;
  final _phone = TextEditingController();
  String? _key;
  bool _working = false;
  String? _problemText;
  FuelSale? _sale;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    super.dispose();
  }

  List<FuelPump> get _mine => widget.st.pumps.where((p) => p.mine).toList();
  int get _pumpN => _pump ?? _mine.first.n;

  void _press(String k) {
    setState(() {
      _key = null;
      if (k == 'x') {
        if (_amount.isNotEmpty) {
          _amount = _amount.substring(0, _amount.length - 1);
        }
      } else if (k == '.') {
        if (!_amount.contains('.') && _amount.isNotEmpty) _amount += '.';
      } else if (_amount.length < 7) {
        final dot = _amount.indexOf('.');
        if (dot >= 0 && _amount.length - dot > 2) return;
        _amount += k;
      }
    });
  }

  String? get _amountOrNull {
    final v = double.tryParse(_amount);
    return v == null || v <= 0 ? null : v.toStringAsFixed(2);
  }

  Future<void> _sell(String method) async {
    final amount = _amountOrNull;
    if (amount == null || _working) return;
    setState(() {
      _working = true;
      _problemText = null;
    });
    _key ??=
        'fw-${DateTime.now().microsecondsSinceEpoch}-$_pumpN$_grade$amount';
    try {
      final s = await ref
          .read(fuelServiceProvider)
          .sell(
            pump: _pumpN,
            grade: _grade,
            amount: amount,
            method: method,
            phone: _phone.text.trim(),
            key: '$_key-$method',
          );
      if (!mounted) return;
      setState(() {
        _sale = s;
        _working = false;
      });
      ref.invalidate(fuelStationProvider);
      ref.invalidate(fuelShiftProvider);
      if (s.waiting) _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _problemText = fuelErrorText(e, fallback: 'The sale was not recorded.');
      });
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(widget.poll, (_) async {
      final s = _sale;
      if (s == null) return;
      try {
        final n = await ref.read(fuelServiceProvider).sale(s.id);
        if (!mounted) return;
        setState(() => _sale = n);
        if (!n.waiting) {
          _timer?.cancel();
          ref.invalidate(fuelStationProvider);
          ref.invalidate(fuelShiftProvider);
        }
      } catch (_) {}
    });
  }

  Future<void> _cancel() async {
    final s = _sale;
    if (s == null) return;
    try {
      await ref.read(fuelServiceProvider).cancelSale(s.id);
      _timer?.cancel();
      if (!mounted) return;
      setState(() {
        _sale = null;
        _key = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _problemText = fuelErrorText(e));
    }
  }

  void _again() {
    _timer?.cancel();
    setState(() {
      _sale = null;
      _amount = '';
      _askPhone = false;
      _phone.clear();
      _key = null;
      _problemText = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final tone = widget.tone;
    final sale = _sale;

    if (sale != null && !sale.waiting) {
      final paid = sale.paid;
      return Column(
        children: [
          WorkNote(
            key: ValueKey(paid ? 'walkin-paid' : 'walkin-cancelled'),
            kind: paid ? WorkNoteKind.confirmed : WorkNoteKind.warning,
            icon: paid
                ? HugeIconsStroke.checkmarkCircle02
                : HugeIconsStroke.alert02,
            text: paid
                ? 'Recorded. Confirmed by the server. Pump ${sale.pump} · ${gradeName(sale.grade)} · ${ghsText(sale.amount)} · ${sale.litres ?? '—'} L by ${sale.method == 'CASH' ? 'cash' : 'MoMo'}.'
                : 'The customer did not pay. Nothing was sold.',
          ),
          if (paid && sale.method == 'CASH') ...[
            const SizedBox(height: 8),
            const WorkNote(
              kind: WorkNoteKind.info,
              icon: HugeIconsStroke.wallet01,
              text: 'Cash is recorded, not settled. Azaman never holds it.',
            ),
          ],
          const SizedBox(height: 14),
          WorkButton(
            key: const ValueKey('walkin-new'),
            label: 'New walk-in sale',
            tone: tone,
            onTap: _again,
          ),
        ],
      );
    }

    final price = widget.st.prices[_grade];
    final amount = _amountOrNull;
    final litres = (amount == null || price == null)
        ? null
        : (double.parse(amount) * 100 / price).toStringAsFixed(2);
    final canSend = amount != null && price != null && !_working;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Walk-in sale',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          'Customer has no app',
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 10),
        _seg(
          colors,
          tone,
          [
            for (final p in _mine)
              ('pump-${p.n}', 'Pump ${p.n}', _pumpN == p.n),
          ],
          (i) => setState(() {
            _pump = _mine[i].n;
            _key = null;
          }),
          prefix: 'walkin-pump',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final g in const ['PETROL', 'DIESEL', 'PREMIUM']) ...[
              Expanded(
                child: GestureDetector(
                  key: ValueKey('walkin-grade-$g'),
                  onTap: () => setState(() {
                    _grade = g;
                    _key = null;
                  }),
                  child: Container(
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _grade == g ? tone.seed : colors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _grade == g ? tone.seed : colors.border,
                      ),
                    ),
                    child: Text(
                      '${gradeName(g)}${widget.st.prices[g] == null ? ' —' : ''}',
                      style: TextStyle(
                        color: _grade == g ? Colors.white : colors.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),
              ),
              if (g != 'PREMIUM') const SizedBox(width: 8),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Text('Amount', style: TextStyle(color: colors.textSecondary)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _amount.isEmpty ? 'GH₵ —' : 'GH₵ $_amount',
                      key: const ValueKey('walkin-amount'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      price == null
                          ? '${gradeName(_grade)} has no price. It cannot be sold.'
                          : (litres == null
                                ? '${priceText(price)} per litre'
                                : 'About $litres L at ${priceText(price)}'),
                      key: const ValueKey('walkin-litres'),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _keypad(colors),
        const SizedBox(height: 10),
        if (_problemText != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: WorkNote(
              key: const ValueKey('walkin-problem'),
              kind: WorkNoteKind.warning,
              icon: HugeIconsStroke.alert02,
              text: _problemText!,
            ),
          ),
        if (sale != null && sale.waiting) ...[
          WorkNote(
            key: const ValueKey('walkin-waiting'),
            kind: WorkNoteKind.pending,
            icon: HugeIconsStroke.clock01,
            text:
                'Waiting for the customer to approve ${ghsText(sale.amount)}. Not paid yet. Do not start the pump.',
          ),
          const SizedBox(height: 10),
          WorkButton(
            key: const ValueKey('walkin-cancel'),
            label: 'Cancel this request',
            kind: WorkButtonKind.dangerOutline,
            onTap: _cancel,
          ),
        ] else if (_askPhone) ...[
          TextField(
            key: const ValueKey('walkin-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            onChanged: (_) => setState(() {}),
            style: TextStyle(color: colors.textPrimary),
            decoration: InputDecoration(
              hintText: 'Their MoMo number (0XXXXXXXXX)',
              filled: true,
              fillColor: colors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: colors.border),
              ),
            ),
          ),
          const SizedBox(height: 10),
          WorkButton(
            key: const ValueKey('walkin-momo-send'),
            label: _working ? 'Sending…' : 'Send MoMo request',
            tone: tone,
            onTap: (canSend && _phoneRe.hasMatch(_phone.text.trim()))
                ? () => _sell('MOMO')
                : null,
          ),
        ] else
          Row(
            children: [
              Expanded(
                child: WorkButton(
                  key: const ValueKey('walkin-cash'),
                  label: _working ? 'Recording…' : 'Cash',
                  kind: WorkButtonKind.quiet,
                  icon: HugeIconsStroke.money01,
                  onTap: canSend ? () => _sell('CASH') : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: WorkButton(
                  key: const ValueKey('walkin-momo'),
                  label: 'Their MoMo',
                  tone: tone,
                  icon: HugeIconsStroke.smartPhone01,
                  onTap: canSend
                      ? () => setState(() => _askPhone = true)
                      : null,
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _seg(
    dynamic colors,
    WorkTone tone,
    List<(String, String, bool)> items,
    void Function(int) onTap, {
    required String prefix,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface as Color,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border as Color),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                key: ValueKey('$prefix-${items[i].$1}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(i),
                child: Container(
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: items[i].$3 ? tone.seed : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    items[i].$2,
                    style: TextStyle(
                      color: items[i].$3
                          ? Colors.white
                          : colors.textSecondary as Color,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _keypad(dynamic colors) {
    Widget key(String k) => Expanded(
      child: GestureDetector(
        key: ValueKey('key-$k'),
        onTap: () => _press(k),
        child: Container(
          height: 48,
          margin: const EdgeInsets.all(4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.surface as Color,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.border as Color),
          ),
          child: k == 'x'
              ? Icon(
                  HugeIconsStroke.delete02,
                  size: 20,
                  color: colors.textPrimary as Color,
                )
              : Text(
                  k,
                  style: TextStyle(
                    color: colors.textPrimary as Color,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
        ),
      ),
    );
    return Column(
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
          ['.', '0', 'x'],
        ])
          Row(children: [for (final k in row) key(k)]),
      ],
    );
  }
}

// ── 4. Shift close and meter readings ───────────────────────────────────────

class _ShiftView extends ConsumerStatefulWidget {
  const _ShiftView({required this.tone, required this.poll});
  final WorkTone tone;
  final Duration poll;

  @override
  ConsumerState<_ShiftView> createState() => _ShiftViewState();
}

class _ShiftViewState extends ConsumerState<_ShiftView> {
  Timer? _timer;
  bool _working = false;
  String? _problemText;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.poll, (_) {
      final s = ref.read(fuelShiftProvider).valueOrNull;
      if (s != null && s.status == 'PENDING_APPROVAL') {
        ref.invalidate(fuelShiftProvider);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _enter(MeterReading r) async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Pump ${r.pump} closing reading'),
        content: TextField(
          key: const ValueKey('reading-field'),
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(hintText: 'Litres, opening ${r.opening}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('reading-save'),
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (v == null || v.isEmpty) return;
    setState(() => _problemText = null);
    try {
      await ref.read(fuelServiceProvider).reading(r.pump, v);
      ref.invalidate(fuelShiftProvider);
    } catch (e) {
      if (mounted) setState(() => _problemText = fuelErrorText(e));
    }
  }

  Future<void> _close() async {
    setState(() {
      _working = true;
      _problemText = null;
    });
    try {
      await ref.read(fuelServiceProvider).closeShift();
      ref.invalidate(fuelShiftProvider);
    } catch (e) {
      _problemText = fuelErrorText(e);
    }
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final tone = widget.tone;
    final shift = ref.watch(fuelShiftProvider);
    return shift.when(
      loading: _busy,
      error: (e, _) => _problem('shift-problem', e, 'The shift did not load.'),
      data: (s) {
        final ready = s.readings.every((r) => r.closing != null);
        final locked = s.status != 'OPEN';
        final diffs = s.readings.map((r) => r.difference).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Close my shift',
              style: TextStyle(color: tone.seed, fontWeight: FontWeight.w700),
            ),
            Text(
              ghsText(s.total),
              key: const ValueKey('shift-total'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 34,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              '${s.sales ?? '—'} sales · your pumps ${s.pumps.join(' and ')}',
              style: TextStyle(color: colors.textSecondary),
            ),
            const SizedBox(height: 12),
            _box(colors, [
              Text(
                'METER READINGS',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
              for (final r in s.readings) ...[
                _line(colors, 'Pump ${r.pump} opening', '${r.opening} L'),
                GestureDetector(
                  key: ValueKey('reading-${r.pump}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: locked ? null : () => _enter(r),
                  child: _line(
                    colors,
                    'Pump ${r.pump} closing',
                    r.closing == null ? 'Enter' : '${r.closing} L',
                    muted: r.closing == null,
                  ),
                ),
              ],
            ]),
            _box(colors, [
              _line(
                colors,
                'MoMo (settled to the station)',
                ghsText(s.momo),
                k: 'shift-momo',
              ),
              _line(colors, 'Cash recorded', ghsText(s.cash), k: 'shift-cash'),
              _line(
                colors,
                'Difference to expected',
                ready && diffs.every((d) => d != null)
                    ? diffs
                          .asMap()
                          .entries
                          .map((e) => 'P${s.readings[e.key].pump} ${e.value} L')
                          .join(' · ')
                    : '—',
                k: 'shift-diff',
              ),
            ]),
            if (_problemText != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: WorkNote(
                  key: const ValueKey('shift-error'),
                  kind: WorkNoteKind.warning,
                  icon: HugeIconsStroke.alert02,
                  text: _problemText!,
                ),
              ),
            if (s.status == 'CLOSED')
              const WorkNote(
                key: ValueKey('shift-closed'),
                kind: WorkNoteKind.confirmed,
                icon: HugeIconsStroke.checkmarkCircle02,
                text: 'Closed. A supervisor approved it.',
              )
            else if (s.status == 'PENDING_APPROVAL')
              const WorkNote(
                key: ValueKey('shift-pending'),
                kind: WorkNoteKind.pending,
                icon: HugeIconsStroke.clock01,
                text:
                    'Sent for approval. Not closed until a supervisor approves it.',
              )
            else ...[
              const WorkNote(
                kind: WorkNoteKind.info,
                icon: HugeIconsStroke.lockKey,
                text:
                    'A supervisor approves the close. You see “Closed” after they do.',
              ),
              const SizedBox(height: 10),
              WorkButton(
                key: const ValueKey('shift-send'),
                label: _working ? 'Sending…' : 'Send close for approval',
                tone: tone,
                onTap: (ready && !_working) ? _close : null,
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _box(dynamic colors, List<Widget> children) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: ShapeDecoration(
      color: colors.surface as Color,
      shape: ContinuousRectangleBorder(
        borderRadius: BorderRadius.circular(40),
        side: BorderSide(color: colors.border as Color),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  Widget _line(
    dynamic colors,
    String l,
    String v, {
    String? k,
    bool muted = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            l,
            style: TextStyle(color: colors.textSecondary as Color),
          ),
        ),
        Text(
          v,
          key: k == null ? null : ValueKey(k),
          textAlign: TextAlign.end,
          style: TextStyle(
            color: muted
                ? colors.textSecondary as Color
                : colors.textPrimary as Color,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}
