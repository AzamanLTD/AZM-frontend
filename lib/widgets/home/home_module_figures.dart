// AZAMAN - PROGRESS ON THE HOME MODULE PILLS
//
// Owner (6 Dec 2026): the Save / P2P / Susu / Bills pills carry a progress
// bar around their outline when something is ACTIVE, and no amount at all.
//
//   Save  -> progress of the goal closest to done        (savings overview)
//   P2P   -> the stage of the member's latest open trade  (GET /trades/active)
//   Susu  -> how far the active group is through its rotation
//   Bills -> no progress: the bills contract publishes which bills are
//            outstanding but no due dates, so "time to next bill" would be
//            invented. Icon and label only until the server sends a due date.
//
// Rules:
//   * Nothing active, or nothing known: no bar. A bar is never drawn from a
//     guess, and a failed load never becomes an empty (0%) bar.
//   * The money lock hides the Save bar (it is a ratio of a balance) and the
//     savings overview is not even requested while money is locked.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/savings_overview_provider.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/services/api_client.dart';

/// One pill's live state: an optional 0..1 progress, whether that progress is
/// in a cautionary state (a disputed trade), and the words a screen reader
/// hears for it.
@immutable
class ModuleFigure {
  const ModuleFigure({this.progress, this.caution = false, this.semantics});

  /// Nothing active or nothing known: no bar.
  static const ModuleFigure none = ModuleFigure();

  final double? progress;
  final bool caution;
  final String? semantics;

  @override
  bool operator ==(Object other) =>
      other is ModuleFigure &&
      other.progress == progress &&
      other.caution == caution &&
      other.semantics == semantics;

  @override
  int get hashCode => Object.hash(progress, caution, semantics);
}

double? _num(Object? v) => v is num ? v.toDouble() : null;

/// Save: progress of the goal closest to done.
ModuleFigure saveFigure({
  required AsyncValue<SavingsOverview>? overview,
  required bool canViewMoney,
}) {
  if (!canViewMoney) return ModuleFigure.none;
  final data = overview?.valueOrNull;
  if (data == null) return ModuleFigure.none;
  final goal = data.mostRelevantGoal();
  if (goal == null) return ModuleFigure.none;
  final current = _num(goal['currentAmountGhs']);
  final target = _num(goal['targetAmountGhs']);
  if (current == null || target == null || target <= 0) {
    return ModuleFigure.none;
  }
  final p = (current / target).clamp(0.0, 1.0);
  final name = goal['name']?.toString();
  return ModuleFigure(
    progress: p,
    semantics:
        '${name == null || name.isEmpty ? 'Closest goal' : name} '
        '${(p * 100).round()} percent saved',
  );
}

/// Susu: where the active group is in its rotation.
ModuleFigure susuFigure(AsyncValue<List<SusuSummary>> groups) {
  final list = groups.valueOrNull;
  if (list == null) return ModuleFigure.none;
  final active = _pick(list);
  if (active == null) return ModuleFigure.none;
  final cycle = active.nextCycle?.cycleNumber;
  final total = active.totalCycles;
  if (cycle == null || total <= 0) return ModuleFigure.none;
  final done = (cycle - 1).clamp(0, total);
  return ModuleFigure(
    progress: done / total,
    semantics: 'cycle $cycle of $total',
  );
}

/// The stages of a P2P trade as the server moves it:
/// PENDING_PAYMENT (1 of 3) -> PAID (2 of 3) -> COMPLETED (done, no longer
/// active). A DISPUTED trade holds where it stopped, shown as caution.
const Map<String, double> kTradeStageProgress = {
  'PENDING': 1 / 3,
  'PENDING_PAYMENT': 1 / 3,
  'PAID': 2 / 3,
  'DISPUTED': 2 / 3,
};

const Map<String, String> _kTradeStageWords = {
  'PENDING': 'waiting for payment',
  'PENDING_PAYMENT': 'waiting for payment',
  'PAID': 'paid, waiting for release',
  'DISPUTED': 'in dispute',
};

/// P2P: the latest open trade's stage. [trades] is the server's list, newest
/// first; null when it is not known.
ModuleFigure p2pFigure(List<Map<String, dynamic>>? trades) {
  if (trades == null || trades.isEmpty) return ModuleFigure.none;
  final status = trades.first['status']?.toString() ?? '';
  final p = kTradeStageProgress[status];
  if (p == null) return ModuleFigure.none;
  final more = trades.length > 1 ? ', ${trades.length} open trades' : '';
  return ModuleFigure(
    progress: p,
    caution: status == 'DISPUTED',
    semantics: 'Trade ${_kTradeStageWords[status]}$more',
  );
}

// Same deterministic choice the Susu pill uses for its destination.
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

/// The member's open trades, newest first. A failure is an error, never an
/// empty list, so the pill cannot claim "no trade" when it does not know.
final homeOpenTradesProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final resp = await apiClient.get('/trades/active');
  if (resp.statusCode != 200) {
    throw Exception('open trades unavailable (${resp.statusCode})');
  }
  final body = jsonDecode(resp.body);
  final raw = body is Map ? body['trades'] : null;
  if (raw is! List) throw Exception('open trades: unexpected shape');
  return raw
      .whereType<Map>()
      .map((t) => Map<String, dynamic>.from(t))
      .toList(growable: false);
});

/// Save: the overview is requested only while money is visible.
final homeSaveFigureProvider = Provider.autoDispose<ModuleFigure>((ref) {
  final canView = ref.watch(moneyAccessProvider.select((m) => m.canViewMoney));
  if (!canView) return ModuleFigure.none;
  return saveFigure(
    overview: ref.watch(savingsOverviewProvider),
    canViewMoney: true,
  );
});

final homeSusuFigureProvider = Provider.autoDispose<ModuleFigure>(
  (ref) => susuFigure(ref.watch(susuListProvider)),
);

final homeP2pFigureProvider = Provider.autoDispose<ModuleFigure>(
  (ref) => p2pFigure(ref.watch(homeOpenTradesProvider).valueOrNull),
);
