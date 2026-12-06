// AZAMAN - LIVE FIGURES UNDER THE HOME MODULES
//
// Each Save / P2P / Susu / Bills bubble can carry one short live figure under
// it and a progress arc on its rim. The rules:
//
//   * A figure comes ONLY from a provider Home already has. Home never starts
//     a fetch for decoration: Save reads the savings overview only when it is
//     already in memory (`ref.exists`), the same rule the reminder deck keeps.
//   * Unknown is "-", never 0. A provider that is loading or failed, or a
//     payload without the field, shows the dash.
//   * Known-empty shows nothing (no group, no goal): there is no fact to show.
//   * Money obeys the money lock. While money is hidden the Save figure is a
//     mask and its goal arc is not drawn, because the arc reveals a ratio of
//     a balance.
//   * P2P and Bills have no source on the device today, so they show no
//     figure. That gap is listed in the PR, not filled with a guess.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/savings_overview_provider.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/utils/az_money.dart';

/// The dash shown when a figure exists in principle but is not known now.
const String kModuleFigureUnknown = '—';

/// The mask shown for a money figure while money is hidden.
const String kModuleFigureMasked = '••••';

/// One module's live state: a short figure, an optional 0..1 progress, and
/// the words a screen reader hears for it.
@immutable
class ModuleFigure {
  const ModuleFigure({this.text, this.progress, this.semantics});

  /// Nothing to show: the module has no source, or nothing is pending.
  static const ModuleFigure none = ModuleFigure();

  /// The source exists but the value is not known right now.
  static const ModuleFigure unknown = ModuleFigure(
    text: kModuleFigureUnknown,
    semantics: 'not available',
  );

  final String? text;
  final double? progress;
  final String? semantics;

  @override
  bool operator ==(Object other) =>
      other is ModuleFigure &&
      other.text == text &&
      other.progress == progress &&
      other.semantics == semantics;

  @override
  int get hashCode => Object.hash(text, progress, semantics);
}

double? _num(Object? v) => v is num ? v.toDouble() : null;

/// Save: the savings total and the closest goal's progress.
///
/// Pure so it can be tested without a network: [overview] is whatever the
/// provider holds, or null when it was never loaded.
ModuleFigure saveFigure({
  required AsyncValue<SavingsOverview>? overview,
  required bool canViewMoney,
}) {
  if (overview == null || overview.hasError) {
    return canViewMoney ? ModuleFigure.unknown : _masked;
  }
  final data = overview.valueOrNull;
  if (data == null) return canViewMoney ? ModuleFigure.unknown : _masked;
  if (!canViewMoney) return _masked;

  final total = _num(data.data['totalSavedGhs']);
  double? progress;
  final goal = data.mostRelevantGoal();
  if (goal != null) {
    final current = _num(goal['currentAmountGhs']);
    final target = _num(goal['targetAmountGhs']);
    if (current != null && target != null && target > 0) {
      progress = (current / target).clamp(0.0, 1.0);
    }
  }
  if (total == null) {
    return ModuleFigure(
      text: kModuleFigureUnknown,
      progress: progress,
      semantics: 'savings total not available',
    );
  }
  final text = AzMoney.ghs(total, compact: total >= 1e5, decimals: 0);
  return ModuleFigure(
    text: text,
    progress: progress,
    semantics: progress == null
        ? '$text saved'
        : '$text saved, closest goal ${(progress * 100).round()} percent',
  );
}

const ModuleFigure _masked = ModuleFigure(
  text: kModuleFigureMasked,
  semantics: 'amount hidden',
);

/// Susu: where the member's active group is in its rotation.
ModuleFigure susuFigure(AsyncValue<List<SusuSummary>> groups) {
  if (groups.hasError) return ModuleFigure.unknown;
  final list = groups.valueOrNull;
  if (list == null) return ModuleFigure.unknown;
  final active = _pick(list);
  if (active == null) return ModuleFigure.none;
  final cycle = active.nextCycle?.cycleNumber;
  final total = active.totalCycles;
  if (cycle == null || total <= 0) return ModuleFigure.unknown;
  final done = (cycle - 1).clamp(0, total);
  return ModuleFigure(
    text: 'Cycle $cycle/$total',
    progress: done / total,
    semantics: 'cycle $cycle of $total',
  );
}

// Same deterministic choice the Susu bubble uses for its destination.
SusuSummary? _pick(List<SusuSummary> groups) {
  SusuSummary? best;
  DateTime? bestRunAt;
  for (final g in groups) {
    if (g.status != SusuStatus.active) continue;
    final runAt = g.nextCycle?.scheduledRunAt;
    if (best == null) {
      best = g;
      bestRunAt = runAt;
      continue;
    }
    if (runAt == null) continue;
    if (bestRunAt == null || runAt.isBefore(bestRunAt)) {
      best = g;
      bestRunAt = runAt;
    }
  }
  return best;
}

/// The Save figure, read the Home way: no fetch is ever started from here.
final homeSaveFigureProvider = Provider.autoDispose<ModuleFigure>((ref) {
  final canView = ref.watch(moneyAccessProvider.select((m) => m.canViewMoney));
  final overview = ref.exists(savingsOverviewProvider)
      ? ref.watch(savingsOverviewProvider)
      : null;
  return saveFigure(overview: overview, canViewMoney: canView);
});

/// The Susu figure, from the list Home already watches for the destination.
final homeSusuFigureProvider = Provider.autoDispose<ModuleFigure>(
  (ref) => susuFigure(ref.watch(susuListProvider)),
);
