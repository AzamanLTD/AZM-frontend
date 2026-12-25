// lib/business_money/money_screen.dart
// =============================================================================
// MONEY: one month, and whether it was a good one.
//
// What was written down here, never money Azaman holds: the page says so. The
// takings less the expenses stand first, with the month before beside them, up
// to the same day while this one still runs. Two bars on one scale show both. Below is what the money went to and every single thing, and
// the one thing to do here: write down an expense.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart' show say;
import 'package:azaman/business_money/expense_screen.dart';
import 'package:azaman/business_money/expense_steps.dart';
import 'package:azaman/business_money/money_data.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/eat/service_scene.dart' show serviceDuration;

/// What money goes to, as the server calls it, with a picture.
const _icons = <String, IconData>{
  'Goods and supplies': HugeIconsStroke.package,
  'Transport and fuel': HugeIconsStroke.truckDelivery,
  'Light, water and internet': HugeIconsStroke.idea01,
  'Rent': HugeIconsStroke.building03,
  'Repairs': HugeIconsStroke.wrench01,
  'Wages': HugeIconsStroke.userGroup,
  'Tax and licences': HugeIconsStroke.legal01,
  'Given back to customers': HugeIconsStroke.moneySend01,
};

IconData spendIcon(String name) => _icons[name] ?? HugeIconsStroke.invoice01;

class MoneyScreen extends ConsumerStatefulWidget {
  const MoneyScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends ConsumerState<MoneyScreen> {
  late DateTime _month = _thisMonth;

  /// Asked for after the newest part of the list.
  List<Expense> _older = const [];
  bool? _olderMore;
  bool _reading = false;

  DateTime get _thisMonth {
    final now = ref.read(azClockProvider)().toUtc();
    return DateTime.utc(now.year, now.month);
  }

  MonthOf get _of => (business: widget.businessId, month: _month);

  void _forgetOlder() {
    _older = const [];
    _olderMore = null;
  }

  Future<void> _refresh() async {
    setState(_forgetOlder);
    ref
      ..invalidate(monthMoneyProvider)
      ..invalidate(spendingProvider);
    try {
      await Future.wait([
        ref.read(monthMoneyProvider(_of).future),
        ref.read(spendingProvider(_of).future),
      ]);
    } catch (_) {
      // The page says it.
    }
  }

  void _show(int months) {
    AzamanHaptics.toggle();
    setState(() {
      _month = DateTime.utc(_month.year, _month.month + months);
      _forgetOlder();
    });
  }

  Future<void> _more(Spending first) async {
    if (_reading) return;
    final of = _of;
    setState(() => _reading = true);
    try {
      final next = await ref
          .read(moneyApiProvider(of.business))
          .spending(of.month, after: (_older.lastOrNull ?? first.all.last).id);
      if (!mounted || of != _of) return;
      setState(() {
        _older = [..._older, ...next.all];
        _olderMore = next.more;
      });
    } catch (e) {
      if (mounted) say(context, plainError(e), problem: true);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _write(List<SpendKind> kinds) async {
    final done = await pushWithHorizontalTransition<WrittenDown>(
      context,
      ExpenseSteps(businessId: widget.businessId, kinds: kinds),
    );
    if (done == null || !mounted) return;
    // It may belong to another month: that is where it can be seen.
    setState(() {
      _month = DateTime.utc(done.expense.at.year, done.expense.at.month);
      _forgetOlder();
    });
    if (done.look) await _open(done.expense);
  }

  Future<void> _open(Expense e) async {
    final changed = await pushWithHorizontalTransition<Object?>(
      context,
      ExpenseScreen(businessId: widget.businessId, expense: e),
    );
    if (changed == true && mounted) await _refresh();
  }

  String get _title => DateFormat(
    _month.year == _thisMonth.year ? 'MMMM' : 'MMMM yyyy',
  ).format(_month);

  @override
  Widget build(BuildContext context) {
    final money = ref.watch(monthMoneyProvider(_of));
    final list = ref.watch(spendingProvider(_of));
    return SettingsPage(
      title: 'Money',
      scrollKey: const PageStorageKey('business-money'),
      onRefresh: _refresh,
      upper: (context, tone, look) => _upper(tone, look, money.valueOrNull),
      lower: (context, tone, look) {
        final error = money.error ?? list.error;
        final m = money.valueOrNull, l = list.valueOrNull;
        if (m == null || l == null) {
          return error != null && !money.isLoading && !list.isLoading
              ? Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: SettingsProblem(
                    tone: tone,
                    text: plainError(error),
                    onRetry: _refresh,
                  ),
                )
              : const Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: AzTurning(size: 26)),
                );
        }
        return _lists(tone, look, m, l);
      },
    );
  }

  Widget _upper(AzTwoTone tone, SettingsLook look, MonthMoney? m) {
    final ink = tone.upper.textPrimary;
    final atEnd = _month == _thisMonth;
    final came = pesewasOf(m?.now.came), went = pesewasOf(m?.now.went);
    final most = math.max(came?.abs() ?? 0, went?.abs() ?? 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('money-before'),
              tooltip: 'The month before',
              onPressed: () => _show(-1),
              icon: Icon(HugeIconsStroke.arrowLeft01, size: 20, color: ink),
            ),
            Expanded(
              child: Text(
                _title,
                key: const ValueKey('money-title'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('money-after'),
              tooltip: 'The month after',
              onPressed: atEnd ? null : () => _show(1),
              icon: Icon(
                HugeIconsStroke.arrowRight01,
                size: 20,
                color: atEnd ? ink.withValues(alpha: 0.25) : ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          m?.running ?? atEnd ? 'Net recorded so far' : 'Net recorded',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: look.upperQuietInk,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            signedCedis(m?.now.left),
            key: const ValueKey('money-left'),
            semanticsLabel: m?.now.left == null ? 'Not known' : null,
            maxLines: 1,
            style: TextStyle(
              color: ink,
              fontSize: 38,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          m == null ? ' ' : _beside(m),
          key: const ValueKey('money-beside'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: look.upperQuietInk,
            fontSize: 13.5,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 16),
        _FlowBar(
          tone: tone,
          look: look,
          name: 'Recorded takings',
          amount: m?.now.came,
          part: most == 0 ? 0 : math.max(0, came ?? 0) / most,
        ),
        const SizedBox(height: 12),
        _FlowBar(
          tone: tone,
          look: look,
          name: 'Recorded expenses',
          amount: m?.now.went,
          part: most == 0 ? 0 : math.max(0, went ?? 0) / most,
          quiet: true,
        ),
        const SizedBox(height: 12),
        Text(
          'What is written down here. Azaman does not hold this money.',
          key: const ValueKey('money-whose'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: look.upperQuietInk,
            fontSize: 12.5,
            height: 1.35,
          ),
        ),
      ],
    );
  }

  String _beside(MonthMoney m) {
    final now = pesewasOf(m.now.left), then = pesewasOf(m.before.left);
    if (now == null) return 'You were not on Azaman yet';
    if (then == null) return 'Your first month on Azaman';
    final before = DateFormat(
      'MMMM',
    ).format(DateTime.utc(_month.year, _month.month - 1));
    final what = m.running ? '$before by this day' : before;
    if (now == then) return 'The same as $what';
    final by = cedis(fromPesewas((now - then).abs()));
    return '$by ${now > then ? 'more' : 'less'} than $what';
  }

  Widget _lists(AzTwoTone tone, SettingsLook look, MonthMoney m, Spending l) {
    final mayWrite =
        (ref
                .watch(handsProvider(widget.businessId))
                .valueOrNull
                ?.can('finance.ledger.manage') ??
            false) &&
        l.kinds.isNotEmpty;
    final all = [...l.all, ..._older];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mayWrite)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: SettingsButton(
              key: const ValueKey('money-write'),
              look: look,
              solid: true,
              icon: HugeIconsStroke.invoice03,
              label: 'Write down an expense',
              onTap: () => _write(l.kinds),
            ),
          ),
        if (m.spentOn.isNotEmpty) ...[
          SettingsGroupTitle('What it went to', look: look),
          SettingsCard(
            tone: tone,
            children: [
              for (final s in m.spentOn)
                SettingsRow(
                  key: ValueKey('went-to-${s.name}'),
                  look: look,
                  icon: spendIcon(s.name),
                  title: s.name,
                  value: signedCedis(s.amount),
                ),
            ],
          ),
        ],
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SettingsNote(
              m.running
                  ? 'Nothing went out yet. A restock and money given back '
                        'stand here by themselves.'
                  : 'Nothing went out.',
              look: look,
            ),
          )
        else ...[
          SettingsGroupTitle('One by one', look: look),
          SettingsCard(
            tone: tone,
            children: [
              for (final e in all)
                SettingsRow(
                  key: ValueKey('expense-${e.id}'),
                  look: look,
                  icon: spendIcon(e.name),
                  title: e.note ?? e.name,
                  subtitle: [
                    DateFormat('EEE d MMM').format(e.at),
                    if (e.takenBack)
                      'Taken back'
                    else if (e.hasPhoto)
                      'Picture',
                  ].join(' · '),
                  value: signedCedis(e.amount),
                  onTap: () => _open(e),
                ),
            ],
          ),
          if (_olderMore ?? l.more)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SettingsButton(
                key: const ValueKey('money-more'),
                look: look,
                label: 'Show more',
                busy: _reading,
                onTap: () => _more(l),
              ),
            ),
        ],
        if (m.notInCedis > 0)
          SettingsNote(
            m.notInCedis == 1
                ? '1 line was not written in cedis and is not counted here.'
                : '${m.notInCedis} lines were not written in cedis and are not '
                      'counted here.',
            look: look,
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// One of the two, on the scale of the larger.
class _FlowBar extends ConsumerWidget {
  const _FlowBar({
    required this.tone,
    required this.look,
    required this.name,
    required this.amount,
    required this.part,
    this.quiet = false,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final String name;
  final String? amount;
  final double part;
  final bool quiet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = tone.upper.textPrimary;
    TextStyle words(FontWeight weight) =>
        TextStyle(color: ink, fontSize: 14, fontWeight: weight);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(name, style: words(FontWeight.w600))),
              Text(
                signedCedis(amount),
                semanticsLabel: amount == null ? 'Not known' : null,
                style: words(FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 12,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: tone.chipFill,
                shape: settingsShape(6),
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: part),
                  duration: serviceDuration(azTierOf(context, ref)),
                  curve: Curves.easeOutCubic,
                  builder: (_, part, _) => FractionallySizedBox(
                    widthFactor: part == 0 ? 0 : part.clamp(0.03, 1),
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: ink.withValues(alpha: quiet ? 0.45 : 1),
                        shape: settingsShape(6),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
