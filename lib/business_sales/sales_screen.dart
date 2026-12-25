// lib/business_sales/sales_screen.dart
// =============================================================================
// SALES: what came in today, and whether that is good.
//
// One figure stands first, with the same weekday a week earlier beside it, up
// to the same moment, so half a day is never put beside a whole one. The bars
// show when it came in; a tap on one says how much. Below is what was sold and
// how it was paid. Only what happened has a row.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_sales/dishes_screen.dart';
import 'package:azaman/business_sales/sales_data.dart';
import 'package:azaman/router/route_registry.dart';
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

const _kinds = <String, (String, IconData)>{
  'TILL': ('Till', HugeIconsStroke.cash01),
  'TABLE': ('Tables', HugeIconsStroke.restaurantTable),
  'ORDER': ('Orders', HugeIconsStroke.shoppingBag01),
  'ROOM': ('Rooms', HugeIconsStroke.bed),
  'TRIP': ('Trips', HugeIconsStroke.bus01),
  'INVOICE': ('Invoices', HugeIconsStroke.invoice01),
};
const _otherKind = ('Other sales', HugeIconsStroke.store01);

const _methods = <String, (String, IconData)>{
  'CASH': ('Cash', HugeIconsStroke.cash01),
  'MOMO': ('Mobile money', HugeIconsStroke.smartPhone01),
  'BANK': ('Bank', HugeIconsStroke.bank),
  'CARD': ('Card', HugeIconsStroke.creditCard),
  'AZAMAN': ('Azaman', HugeIconsStroke.wallet01),
};
const _otherMethod = ('Not written down', HugeIconsStroke.moreHorizontal);

class SalesScreen extends ConsumerStatefulWidget {
  const SalesScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends ConsumerState<SalesScreen> {
  late DateTime _day = _today;
  int _days = 1;

  /// The bar somebody tapped.
  DateTime? _bar;

  DateTime get _today => ghanaDay(ref.read(azClockProvider)());
  SalesOf get _of => (business: widget.businessId, day: _day, days: _days);

  Future<void> _refresh() async {
    ref.invalidate(salesProvider);
    try {
      await ref.read(salesProvider(_of).future);
    } catch (_) {
      // The page says it.
    }
  }

  void _show(DateTime day, {int? days}) {
    final today = _today;
    AzamanHaptics.toggle();
    setState(() {
      _day = day.isAfter(today) ? today : day;
      _days = days ?? _days;
      _bar = null;
    });
  }

  String get _title {
    final today = _today;
    if (_days == 7) {
      if (_day == today) return 'Last 7 days';
      final first = _day.subtract(const Duration(days: 6));
      return '${DateFormat(first.month == _day.month ? 'd' : 'd MMM').format(first)}'
          ' to ${DateFormat('d MMM').format(_day)}';
    }
    return switch (today.difference(_day).inDays) {
      0 => 'Today',
      1 => 'Yesterday',
      _ => DateFormat('EEEE d MMMM').format(_day),
    };
  }

  @override
  Widget build(BuildContext context) {
    final sales = ref.watch(salesProvider(_of));
    return SettingsPage(
      title: 'Sales',
      scrollKey: const PageStorageKey('business-sales'),
      onRefresh: _refresh,
      upper: (context, tone, look) => _upper(tone, look, sales),
      lower: (context, tone, look) => sales.when(
        skipLoadingOnRefresh: true,
        skipError: true,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 60),
          child: Center(child: AzTurning(size: 26)),
        ),
        error: (e, _) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsProblem(
            tone: tone,
            text: plainError(e),
            onRetry: _refresh,
          ),
        ),
        data: (s) => _lists(tone, look, s),
      ),
    );
  }

  Widget _upper(AzTwoTone tone, SettingsLook look, AsyncValue<Sales> sales) {
    final ink = tone.upper.textPrimary;
    final s = sales.valueOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SpanChoice(
          tone: tone,
          look: look,
          days: _days,
          onDays: (days) => _show(_day, days: days),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            IconButton(
              key: const ValueKey('sales-before'),
              tooltip: _days == 1 ? 'The day before' : 'The 7 days before',
              onPressed: () => _show(_day.subtract(Duration(days: _days))),
              icon: Icon(HugeIconsStroke.arrowLeft01, size: 20, color: ink),
            ),
            Expanded(
              child: Text(
                _title,
                key: const ValueKey('sales-title'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('sales-after'),
              tooltip: _days == 1 ? 'The day after' : 'The 7 days after',
              onPressed: _day == _today
                  ? null
                  : () => _show(_day.add(Duration(days: _days))),
              icon: Icon(
                HugeIconsStroke.arrowRight01,
                size: 20,
                color: _day == _today ? ink.withValues(alpha: 0.25) : ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            s?.taken == null ? '—' : signedCedis(s!.taken!),
            key: const ValueKey('sales-taken'),
            semanticsLabel: s?.taken == null ? 'Not known' : null,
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
          s == null ? ' ' : _second(s),
          key: const ValueKey('sales-beside'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: look.upperQuietInk,
            fontSize: 13.5,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 14),
        SalesBars(
          tone: tone,
          look: look,
          steps: s?.steps ?? const [],
          byDay: _days == 7,
          chosen: _bar,
          onTap: (at) {
            AzamanHaptics.toggle();
            setState(() => _bar = _bar == at ? null : at);
          },
        ),
      ],
    );
  }

  /// Under the figure: the tapped bar, or how it stands beside before.
  String _second(Sales s) {
    for (final step in s.steps) {
      if (step.at == _bar && step.pesewas != null) {
        return '${_stepWords(step.at, s.days == 7)}: ${_money(step.pesewas!)}';
      }
    }
    final beside = s.beside;
    if (s.taken == null) return 'You were not on Azaman yet';
    final sold = s.payments == null
        ? null
        : s.payments == 1
        ? '1 payment'
        : '${s.payments} payments';
    if (beside == null) return sold ?? '';
    final weekday = DateFormat('EEEE').format(s.last);
    final then = s.days == 7
        ? 'the 7 days before'
        : s.running
        ? 'last $weekday by this time'
        : 'the $weekday before';
    final words = switch (beside.turn) {
      SalesTurn.same => 'The same as $then',
      SalesTurn.more => '${cedis(beside.by)} more than $then',
      SalesTurn.less => '${cedis(beside.by)} less than $then',
    };
    return [?sold, words].join('\n');
  }

  /// A restaurant's own part of the report, for whoever the server gives it to.
  bool get _seesTables {
    final hands = ref.watch(handsProvider(widget.businessId)).valueOrNull;
    return hands != null &&
        hands.kind == 'FOOD_BEVERAGE' &&
        (hands.can('restaurant.reports.view') || hands.can('analytics.view'));
  }

  Widget _lists(AzTwoTone tone, SettingsLook look, Sales s) {
    Widget line(
      SalesLine of,
      Map<String, (String, IconData)> names,
      (String, IconData) other,
    ) {
      final (name, icon) = names[of.key] ?? other;
      return SettingsRow(
        key: ValueKey('sales-${of.key}'),
        look: look,
        icon: icon,
        title: name,
        subtitle: switch (of.count) {
          null || 0 => null,
          1 => '1 payment',
          final n => '$n payments',
        },
        value: signedCedis(of.amount),
      );
    }

    Widget out(String key, IconData icon, String title, String amount) =>
        SettingsRow(
          key: ValueKey('sales-$key'),
          look: look,
          icon: icon,
          title: title,
          value: signedCedis(amount),
        );
    bool any(String? amount) => (pesewasOf(amount) ?? 0) != 0;
    final more = [
      if (any(s.corrected))
        out(
          'corrected',
          HugeIconsStroke.undo,
          'Taken back from earlier sales',
          s.corrected!,
        ),
      if (any(s.givenBack))
        out(
          'given-back',
          HugeIconsStroke.moneySend01,
          'Given back to customers',
          s.givenBack!,
        ),
      if (any(s.spent))
        out('spent', HugeIconsStroke.invoice01, 'Spent', s.spent!),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.nothing)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SettingsNote(
              s.running
                  ? 'Nothing came in yet. A sale stands here as soon as it is '
                        'paid.'
                  : 'Nothing came in.',
              look: look,
            ),
          ),
        if (s.parts.isNotEmpty) ...[
          SettingsGroupTitle('What was sold', look: look),
          SettingsCard(
            tone: tone,
            children: [for (final p in s.parts) line(p, _kinds, _otherKind)],
          ),
        ],
        if (s.methods.isNotEmpty) ...[
          SettingsGroupTitle('How it was paid', look: look),
          SettingsCard(
            tone: tone,
            children: [
              for (final m in s.methods) line(m, _methods, _otherMethod),
            ],
          ),
        ],
        if (more.isNotEmpty) ...[
          SettingsGroupTitle('Money out', look: look),
          SettingsCard(tone: tone, children: more),
        ],
        const SizedBox(height: 14),
        SettingsCard(
          tone: tone,
          children: [
            if (_seesTables)
              SettingsRow(
                key: const ValueKey('sales-dishes'),
                look: look,
                icon: HugeIconsStroke.restaurant01,
                title: 'Dishes and tables',
                subtitle: 'What sells most and least, tables and waiters',
                onTap: () => pushWithHorizontalTransition<void>(
                  context,
                  DishesScreen(of: _of, days: _title),
                ),
              ),
            SettingsRow(
              key: const ValueKey('sales-month'),
              look: look,
              icon: HugeIconsStroke.coins01,
              title: 'The whole month',
              subtitle: 'What came in, what went out and what is left',
              onTap: () =>
                  context.push(AzRoutes.businessMoney(widget.businessId)),
            ),
          ],
        ),
        if (s.notInCedis > 0)
          SettingsNote(
            s.notInCedis == 1
                ? '1 payment was not written in cedis and is not counted here.'
                : '${s.notInCedis} payments were not written in cedis and are '
                      'not counted here.',
            look: look,
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

String _money(int pesewas) => signedCedis(fromPesewas(pesewas));

String _stepWords(DateTime at, bool byDay) => byDay
    ? DateFormat('EEEE d MMMM').format(at)
    : '${DateFormat('HH:mm').format(at)} to '
          '${DateFormat('HH:mm').format(at.add(const Duration(hours: 1)))}';

/// One day, or seven.
class _SpanChoice extends StatelessWidget {
  const _SpanChoice({
    required this.tone,
    required this.look,
    required this.days,
    required this.onDays,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final int days;
  final ValueChanged<int> onDays;

  @override
  Widget build(BuildContext context) {
    Widget one(int value, String words) {
      final chosen = value == days;
      return Expanded(
        child: Semantics(
          button: true,
          selected: chosen,
          child: Material(
            color: chosen ? look.solid : Colors.transparent,
            shape: settingsShape(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('sales-days-$value'),
              onTap: chosen ? null : () => onDays(value),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(
                  child: Text(
                    words,
                    style: TextStyle(
                      color: chosen ? look.onSolid : look.upperQuietInk,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: tone.chipFill,
      shape: settingsShape(20),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(children: [one(1, 'Day'), one(7, '7 days')]),
      ),
    );
  }
}

/// When it came in. A time that has not come yet is a dot on the ground line,
/// a time when nothing came in is a short stub: they are not the same thing.
class SalesBars extends ConsumerWidget {
  const SalesBars({
    super.key,
    required this.tone,
    required this.look,
    required this.steps,
    required this.byDay,
    required this.chosen,
    required this.onTap,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final List<SalesStep> steps;
  final bool byDay;
  final DateTime? chosen;
  final ValueChanged<DateTime> onTap;

  static const double height = 92;

  /// A day shows from six to ten in the evening, and more when something came
  /// in outside of that.
  List<SalesStep> get _shown {
    if (byDay || steps.length != 24) return steps;
    bool sold(SalesStep s) => (s.pesewas ?? 0) != 0;
    final first = steps.indexWhere(sold), last = steps.lastIndexWhere(sold);
    return steps.sublist(
      first < 0 ? 6 : math.min(6, first),
      (last < 0 ? 21 : math.max(21, last)) + 1,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = _shown;
    final most = shown.fold<int>(0, (m, s) => math.max(m, s.pesewas ?? 0));
    final still = serviceDuration(azTierOf(context, ref));
    final ink = tone.upper.textPrimary;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: SizedBox(
        height: height + 24,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, step) in shown.indexed)
              Expanded(child: _bar(step, i, shown.length, most, still, ink)),
          ],
        ),
      ),
    );
  }

  Widget _bar(
    SalesStep step,
    int i,
    int all,
    int most,
    Duration still,
    Color ink,
  ) {
    final amount = step.pesewas;
    final isChosen = step.at == chosen;
    final faint = chosen != null && !isChosen;
    final tall = amount == null || amount <= 0 || most == 0
        ? 4.0
        : math.max(6.0, height * amount / most);
    final color = switch (amount) {
      null => ink.withValues(alpha: 0.14),
      0 => ink.withValues(alpha: 0.28),
      < 0 => look.danger,
      _ => ink.withValues(alpha: faint ? 0.38 : 1),
    };
    final label = byDay
        ? DateFormat('EEE').format(step.at)
        : i % 4 == 0
        ? DateFormat('HH').format(step.at)
        : '';
    return Semantics(
      button: amount != null,
      selected: isChosen,
      label:
          '${_stepWords(step.at, byDay)}, '
          '${amount == null ? 'not yet' : _money(amount)}',
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('bar-${step.at.toIso8601String()}'),
        behavior: HitTestBehavior.opaque,
        onTap: amount == null ? null : () => onTap(step.at),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: AnimatedContainer(
                  duration: still,
                  curve: Curves.easeOutCubic,
                  height: tall,
                  width: amount == null ? 4 : (byDay ? 26 : 11),
                  decoration: ShapeDecoration(
                    color: color,
                    shape: settingsShape(byDay ? 9 : 5),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 22,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: OverflowBox(
                  maxWidth: 40,
                  child: Text(
                    label,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: look.upperQuietInk, fontSize: 11.5),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
