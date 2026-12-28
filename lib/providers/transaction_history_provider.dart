import 'dart:convert';
import 'auth_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/services/api_client.dart';

/// Categorises a raw backend [TransactionType] enum into one of three
/// UI-facing buckets: `DEPOSIT`, `WITHDRAWAL`, or `TRANSFER`.
///
//  'in' / 'deposit'   → Deposit   (green / arrow-down)
//  'out' / 'withdrawal' → Withdrawal (red / arrow-up)
//  'internal' / 'transfer' → Transfer  (blue / swap icon)
String _categorize(String rawType) {
  const deposits = <String>{
    'DEPOSIT_FIAT',
    'DEPOSIT_CRYPTO',
    'SUSU_PAYOUT',
    'VAULT_RELEASE',
    'AZM_REWARD',
    'SUSU_REFUND',
    'SUSU_PROFIT',
    'TICKET_ESCROW_RELEASE',
    'TICKET_ESCROW_REFUND',
    'BUSINESS_INVOICE_RECEIPT',
    'PAYROLL_DISBURSEMENT',
  };
  const withdrawals = <String>{
    'WITHDRAWAL_FIAT',
    'WITHDRAWAL_CRYPTO',
    'SUSU_CONTRIBUTION',
    'VAULT_DEPOSIT',
    'SUSU_SEIZURE',
    'TICKET_ESCROW_FUND',
    'TICKET_ESCROW_FEE',
    'BUSINESS_INVOICE_PAYMENT',
    'EWA_WITHDRAWAL',
  };
  const transfers = <String>{
    'INTERNAL_TRANSFER',
    'SMART_ROUTE_RUN',
    'P2P_TRADE',
  };

  final upper = rawType.toUpperCase();
  if (deposits.contains(upper)) return 'DEPOSIT';
  if (withdrawals.contains(upper)) return 'WITHDRAWAL';
  if (transfers.contains(upper)) return 'TRANSFER';

  // Fallback heuristics for any future enum values.
  if (upper.contains('DEPOSIT') ||
      upper.contains('PAYOUT') ||
      upper.contains('REWARD') ||
      upper.contains('RELEASE') ||
      upper.contains('REFUND') ||
      upper.contains('RECEIPT') ||
      upper.contains('DISBURSEMENT')) {
    return 'DEPOSIT';
  }
  if (upper.contains('WITHDRAWAL') ||
      upper.contains('CONTRIBUTION') ||
      upper.contains('SEIZURE') ||
      upper.contains('FUND') ||
      upper.contains('FEE') ||
      upper.contains('PAYMENT')) {
    return 'WITHDRAWAL';
  }
  if (upper.contains('TRANSFER') ||
      upper.contains('ROUTE') ||
      upper.contains('P2P')) {
    return 'TRANSFER';
  }
  return 'DEPOSIT';
}

/// A figure as the server sends it: a JSON number, or a decimal string such as
/// "12.00" (cedi ledger entries). Null when there is none.
double? _figure(Object? value) =>
    value is num ? value.toDouble() : double.tryParse('${value ?? ''}');

class TransactionRecord {
  final String id;
  final String
  rawType; // Backend enum: DEPOSIT_FIAT, WITHDRAWAL_CRYPTO, INTERNAL_TRANSFER, etc.
  final double amountUsdc;
  final double feeUsdc;
  final String status;
  final DateTime createdAt;
  final Map<String, dynamic>? metadata;
  final String? txHash;
  final String? providerRef;

  /// The cedi amount in the ledger's own column. Cedi entries carry it here
  /// with a USDC amount of zero.
  final double? ledgerGhs;

  TransactionRecord({
    required this.id,
    required this.rawType,
    required this.amountUsdc,
    this.feeUsdc = 0,
    this.status = 'COMPLETED',
    required this.createdAt,
    this.metadata,
    this.txHash,
    this.providerRef,
    this.ledgerGhs,
  });

  /// UI-facing category: `DEPOSIT`, `WITHDRAWAL`, or `TRANSFER`.
  String get category => _categorize(rawType);

  /// Centralised direction semantics (audit §4): ONE source of truth for
  /// whether a record moves funds OUT of the wallet or INTO it, consumed
  /// by BOTH rendering (the +/- sign and colour on the activity surface)
  /// and actions (Send-Again eligibility). An explicit metadata
  /// `direction` flag wins ('out'/'outbound'/'in'/'inbound') so backends
  /// that normalise amounts to absolute values stay truthful; otherwise
  /// use the signed ledger amount for the recorded currency. No consumer may re-derive this.
  bool get isOutbound {
    final direction = metadata?['direction']?.toString().toLowerCase();
    if (direction == 'out' || direction == 'outbound') return true;
    if (direction == 'in' || direction == 'inbound') return false;
    return amountUsdc == 0 && ledgerGhs != null
        ? ledgerGhs! < 0
        : amountUsdc < 0;
  }

  /// The complement of [isOutbound] — a record with no direction signal
  /// and a non-negative amount reads as a credit.
  bool get isInbound => !isOutbound;

  String get provider => metadata?['provider']?.toString() ?? '';
  double get amountGhs =>
      _figure(metadata?['amountGhs']) ?? ledgerGhs?.abs() ?? 0;
  double get rateAtInitiation => _figure(metadata?['rateAtInitiation']) ?? 0;

  /// Counterparty name or AZM-ID if available in metadata.
  String get counterparty =>
      metadata?['counterparty']?.toString() ??
      metadata?['recipientName']?.toString() ??
      metadata?['senderName']?.toString() ??
      metadata?['recipientAzamId']?.toString() ??
      '';

  /// Human-readable description derived from metadata or type.
  String get description => metadata?['description']?.toString() ?? '';

  factory TransactionRecord.fromJson(Map<String, dynamic> json) {
    return TransactionRecord(
      id: json['id']?.toString() ?? '',
      rawType: json['type']?.toString() ?? 'DEPOSIT_FIAT',
      amountUsdc: _figure(json['amountUsdc']) ?? 0,
      feeUsdc: _figure(json['feeUsdc']) ?? 0,
      ledgerGhs: _figure(json['amountGhs']),
      status: json['status']?.toString() ?? '',
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      metadata: json['metadata'] is Map<String, dynamic>
          ? json['metadata']
          : (json['metadata'] is Map
                ? Map<String, dynamic>.from(json['metadata'])
                : null),
      txHash: json['txHash']?.toString(),
      providerRef: json['providerRef']?.toString(),
    );
  }
}

class TransactionHistoryState {
  final List<TransactionRecord> items;
  final bool isLoading;
  final bool hasMore;
  final String? nextCursor;
  final String filter;
  final String? error;

  const TransactionHistoryState({
    this.items = const [],
    this.isLoading = false,
    this.hasMore = true,
    this.nextCursor,
    this.filter = 'ALL',
    this.error,
  });

  TransactionHistoryState copyWith({
    List<TransactionRecord>? items,
    bool? isLoading,
    bool? hasMore,
    String? nextCursor,
    String? filter,
    String? error,
    bool clearError = false,
    bool clearCursor = false,
  }) {
    return TransactionHistoryState(
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      nextCursor: clearCursor ? null : nextCursor ?? this.nextCursor,
      filter: filter ?? this.filter,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class TransactionHistoryNotifier
    extends StateNotifier<TransactionHistoryState> {
  TransactionHistoryNotifier() : super(const TransactionHistoryState());

  int _request = 0;

  /// Fetch the next page of transactions from the real backend API.
  /// Uses cursor-based pagination matching GET /api/finance/transactions.
  Future<void> loadMore() async {
    if (!mounted || state.isLoading || !state.hasMore) return;
    final request = ++_request;
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      // Build query string from filter + cursor.
      final params = <String, String>{};
      if (state.filter != 'ALL') {
        params['filter'] = state.filter;
      }
      if (state.nextCursor != null && state.nextCursor!.isNotEmpty) {
        params['cursor'] = state.nextCursor!;
      }
      final query = params.isEmpty
          ? ''
          : '?${Uri(queryParameters: params).query}';

      final response = await apiClient.get('/finance/transactions$query');

      if (!mounted || request != _request) return;
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        final List txnsJson = body['transactions'] ?? [];
        final hasMore = body['hasMore'] ?? false;
        final nextCursor = body['nextCursor']?.toString();

        final newItems = txnsJson
            .map<TransactionRecord>(
              (json) => TransactionRecord.fromJson(
                json is Map<String, dynamic>
                    ? json
                    : Map<String, dynamic>.from(json),
              ),
            )
            .toList();

        state = state.copyWith(
          items: [...state.items, ...newItems],
          isLoading: false,
          hasMore: hasMore,
          nextCursor: nextCursor,
          clearCursor: nextCursor == null,
        );
        debugPrint(
          '[TransactionHistory] Loaded ${newItems.length} txns, hasMore=$hasMore',
        );
      } else {
        state = state.copyWith(
          isLoading: false,
          error: 'Failed to load transactions',
        );
      }
    } catch (e) {
      if (!mounted || request != _request) return;
      debugPrint('[TransactionHistory] Fetch error: $e');
      state = state.copyWith(
        isLoading: false,
        error: 'Could not load transactions. Pull to retry.',
      );
    }
  }

  /// Refresh from scratch (clears items + cursor, then fetches).
  Future<void> refresh() async {
    if (!mounted) return;
    state = TransactionHistoryState(filter: state.filter);
    await loadMore();
  }

  void setFilter(String filter) {
    if (!mounted || filter == state.filter) return;
    state = TransactionHistoryState(filter: filter);
    loadMore();
  }
}

final transactionHistoryProvider =
    StateNotifierProvider<TransactionHistoryNotifier, TransactionHistoryState>((
      ref,
    ) {
      ref.watch(authProvider.select((auth) => auth.user?.id));
      return TransactionHistoryNotifier();
    });
