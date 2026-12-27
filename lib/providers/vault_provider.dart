// =============================================================================
// VAULT PROVIDER  (Master Sprint, 2026-05-27)
//
// Riverpod state for the Solo Vault feature. Two notifiers:
//   • vaultsProvider          → AsyncNotifier<List<Vault>>
//   • vaultDetailProvider     → family<AsyncNotifier<Vault?>, String>
//
// All requests funnel through the canonical apiClient. Mutations bump the
// list provider so the dashboard re-renders when the user returns.
// =============================================================================

import 'dart:convert';
import 'member_records.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/providers/auth_provider.dart';

// ── Models ─────────────────────────────────────────────────────────────────

class Vault {
  final String id;
  final String name;
  final double targetAmountUsdc;
  final double currentAmountUsdc;
  final String status; // ACTIVE | COMPLETED | BROKEN_EARLY | CANCELLED
  final DateTime startDate;
  final DateTime maturityDate;
  final DateTime? completedAt;
  final DateTime? brokenAt;
  final bool isLocked;
  final double earlyBreakPenaltyPct;

  // Auto-rule
  final bool autoRuleEnabled;
  final double? autoRuleAmountUsdc;
  final String? autoRuleFrequency; // DAILY|WEEKLY|BIWEEKLY|MONTHLY
  final DateTime? autoRuleNextRun;

  // Gamification
  final int streakCount;
  final int longestStreak;
  final int missedCount;
  final double consistencyScore;
  final double totalAzmEarned;
  final Map<String, dynamic>? receiptSnapshot;

  // ── Phase 3: DeFi Yield ──
  final bool yieldEnabled;
  final String? yieldStrategy;
  final double yieldApr;
  final double yieldEarnedUsdc;
  final DateTime? yieldLastCompoundAt;
  final bool yieldAutoCompound;

  Vault({
    required this.id,
    required this.name,
    required this.targetAmountUsdc,
    required this.currentAmountUsdc,
    required this.status,
    required this.startDate,
    required this.maturityDate,
    this.completedAt,
    this.brokenAt,
    required this.isLocked,
    required this.earlyBreakPenaltyPct,
    required this.autoRuleEnabled,
    this.autoRuleAmountUsdc,
    this.autoRuleFrequency,
    this.autoRuleNextRun,
    required this.streakCount,
    required this.longestStreak,
    required this.missedCount,
    required this.consistencyScore,
    required this.totalAzmEarned,
    this.receiptSnapshot,
    this.yieldEnabled = false,
    this.yieldStrategy,
    this.yieldApr = 0,
    this.yieldEarnedUsdc = 0,
    this.yieldLastCompoundAt,
    this.yieldAutoCompound = true,
  });

  factory Vault.fromJson(Map<String, dynamic> j) => Vault(
    id: j['id'] as String,
    name: j['name'] as String,
    targetAmountUsdc: _num(j['targetAmountUsdc']),
    currentAmountUsdc: _num(j['currentAmountUsdc']),
    status: j['status'] as String,
    startDate: DateTime.parse(j['startDate']),
    maturityDate: DateTime.parse(j['maturityDate']),
    completedAt: j['completedAt'] != null
        ? DateTime.tryParse(j['completedAt'])
        : null,
    brokenAt: j['brokenAt'] != null ? DateTime.tryParse(j['brokenAt']) : null,
    isLocked: j['isLocked'] as bool? ?? true,
    earlyBreakPenaltyPct: _num(j['earlyBreakPenaltyPct']),
    autoRuleEnabled: j['autoRuleEnabled'] as bool? ?? false,
    autoRuleAmountUsdc: j['autoRuleAmountUsdc'] != null
        ? _num(j['autoRuleAmountUsdc'])
        : null,
    autoRuleFrequency: j['autoRuleFrequency'] as String?,
    autoRuleNextRun: j['autoRuleNextRun'] != null
        ? DateTime.tryParse(j['autoRuleNextRun'])
        : null,
    streakCount: (j['streakCount'] as num?)?.toInt() ?? 0,
    longestStreak: (j['longestStreak'] as num?)?.toInt() ?? 0,
    missedCount: (j['missedCount'] as num?)?.toInt() ?? 0,
    consistencyScore: _num(j['consistencyScore']),
    totalAzmEarned: _num(j['totalAzmEarned']),
    receiptSnapshot: j['receiptSnapshot'] as Map<String, dynamic>?,
    yieldEnabled: j['yieldEnabled'] as bool? ?? false,
    yieldStrategy: j['yieldStrategy'] as String?,
    yieldApr: _num(j['yieldApr']),
    yieldEarnedUsdc: _num(j['yieldEarnedUsdc']),
    yieldLastCompoundAt: j['yieldLastCompoundAt'] != null
        ? DateTime.tryParse(j['yieldLastCompoundAt'])
        : null,
    yieldAutoCompound: j['yieldAutoCompound'] as bool? ?? true,
  );

  double get progressFraction => targetAmountUsdc <= 0
      ? 0
      : (currentAmountUsdc / targetAmountUsdc).clamp(0, 1);
}

class VaultDeposit {
  final String id;
  final double amountUsdc;
  final String type; // MANUAL | AUTO_RULE | BONUS
  final String
  status; // COMPLETED | FAILED_INSUFFICIENT | FAILED_OTHER | PENDING
  final double azmAwarded;
  final Map<String, dynamic>? azmBreakdown;
  final String? failureReason;
  final DateTime createdAt;

  VaultDeposit({
    required this.id,
    required this.amountUsdc,
    required this.type,
    required this.status,
    required this.azmAwarded,
    this.azmBreakdown,
    this.failureReason,
    required this.createdAt,
  });

  factory VaultDeposit.fromJson(Map<String, dynamic> j) => VaultDeposit(
    id: j['id'],
    amountUsdc: _num(j['amountUsdc']),
    type: j['type'],
    status: j['status'],
    azmAwarded: _num(j['azmAwarded']),
    azmBreakdown: j['azmBreakdown'] as Map<String, dynamic>?,
    failureReason: j['failureReason'],
    createdAt: DateTime.parse(j['createdAt']),
  );
}

double _num(dynamic v) {
  if (v == null) return 0.0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0.0;
}

// ── Providers ──────────────────────────────────────────────────────────────

class VaultsNotifier extends MemberRecords<List<Vault>> {
  // r42 key lifecycle: per-target keys (deposit / break per vault), held on
  // the notifier so they persist across the user's retries of the same
  // logical action. A lost response may mean the server already committed
  // the debit — the retry MUST reuse the same key.
  // r42: stable per-vault logical-action ids — postFinancial arms the
  // DURABLE key per (action, vault), surviving provider/app recreation.
  // r42 OPERATION-INSTANCE MODEL: the action ids name the operation TYPES
  // (target-specific recovery namespaces). Each genuinely new deposit /
  // break gets a fresh durable INSTANCE; the refs are per-target retry
  // handles — a re-tap after a lost response retries the SAME instance
  // (same key), and operations on different vaults stay independent.
  String _depositAction(String vaultId) => 'vault.deposit.$vaultId';
  String _breakAction(String vaultId) => 'vault.break.$vaultId';
  final Map<String, FinancialOperationRef> _depositRefs = {};
  final Map<String, FinancialOperationRef> _breakRefs = {};
  @override
  Future<List<Vault>> build() => loadForMember(const [], _fetch);

  Future<List<Vault>> _fetch() async {
    final res = await apiClient.get('/vaults');
    if (res.statusCode != 200) {
      throw Exception('Failed to load vaults (${res.statusCode})');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['vaults'] as List<dynamic>? ?? const [];
    return list.map((e) => Vault.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> refresh() => refreshRecords(_fetch);

  Future<Vault> create({
    required String name,
    required double targetAmountUsdc,
    required DateTime maturityDate,
    Map<String, dynamic>? autoRule,
  }) async {
    final ticket = session;
    final res = await apiClient.post('/vaults', {
      'name': name,
      'targetAmountUsdc': targetAmountUsdc,
      'maturityDate': maturityDate.toIso8601String(),
      'rulesAccepted': true,
      if (autoRule != null) 'autoRule': autoRule,
    });
    requireSession(ticket);
    if (res.statusCode != 201) {
      final msg = _msg(res.body);
      throw Exception(msg);
    }
    await refresh();
    requireSession(ticket);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return Vault.fromJson(body['vault']);
  }

  Future<void> deposit(String vaultId, double amountUsdc) async {
    // r42: vault deposits lock USDC — one key per logical deposit,
    // reused across retries of that deposit.
    final ticket = session;
    final res = await apiClient.postFinancial(
      '/vaults/$vaultId/deposit',
      {'amountUsdc': amountUsdc},
      operationType: _depositAction(vaultId),
      ref: _depositRefs.putIfAbsent(vaultId, () => FinancialOperationRef()),
    );
    requireSession(ticket);
    if (res.statusCode != 200) throw Exception(_msg(res.body));
    await refresh();
    requireSession(ticket);
  }

  Future<void> setAutoRule(
    String vaultId, {
    required bool enabled,
    double? amountUsdc,
    String? frequency,
  }) async {
    final ticket = session;
    final res = await apiClient.post('/vaults/$vaultId/auto-rule', {
      'enabled': enabled,
      if (amountUsdc != null) 'amountUsdc': amountUsdc,
      if (frequency != null) 'frequency': frequency,
    });
    requireSession(ticket);
    if (res.statusCode != 200) throw Exception(_msg(res.body));
    await refresh();
    requireSession(ticket);
  }

  Future<void> breakEarly(String vaultId) async {
    // r42: breaking early moves the locked funds back — one key per
    // logical break action, reused across retries of that break.
    final ticket = session;
    final res = await apiClient.postFinancial(
      '/vaults/$vaultId/break',
      {'confirmedBreak': true},
      operationType: _breakAction(vaultId),
      ref: _breakRefs.putIfAbsent(vaultId, () => FinancialOperationRef()),
    );
    requireSession(ticket);
    if (res.statusCode != 200) {
      // Answered, but not the expected 200: the server's own words.
      throw ApiException(message: _msg(res.body), statusCode: res.statusCode);
    }
    await refresh();
    requireSession(ticket);
  }

  String _msg(String body) {
    try {
      final m = jsonDecode(body) as Map<String, dynamic>;
      return m['message']?.toString() ?? 'Vault request failed';
    } catch (_) {
      return 'Vault request failed';
    }
  }
}

final vaultsProvider = AsyncNotifierProvider<VaultsNotifier, List<Vault>>(
  VaultsNotifier.new,
);

// Detail provider — keyed by vault id
final vaultDetailProvider = FutureProvider.family<Vault?, String>((
  ref,
  vaultId,
) async {
  ref.watch(authProvider.select((auth) => auth.user?.id));
  if (ref.state.hasValue) {
    ref.state = const AsyncData(null);
    ref.state = const AsyncLoading();
  }
  final res = await apiClient.get('/vaults/$vaultId');
  if (res.statusCode != 200) return null;
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  return Vault.fromJson(body['vault']);
});

final vaultDepositsProvider = FutureProvider.family<List<VaultDeposit>, String>(
  (ref, vaultId) async {
    ref.watch(authProvider.select((auth) => auth.user?.id));
    if (ref.state.hasValue) {
      ref.state = const AsyncData([]);
      ref.state = const AsyncLoading();
    }
    final res = await apiClient.get('/vaults/$vaultId/deposits?limit=50');
    if (res.statusCode != 200) return const [];
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['deposits'] as List<dynamic>? ?? const [];
    return list.map((e) => VaultDeposit.fromJson(e)).toList();
  },
);
