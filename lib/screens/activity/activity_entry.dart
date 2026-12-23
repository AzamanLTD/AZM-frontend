// =============================================================================
// ACTIVITY ENTRY — what one ledger record says, reduced for the screen.
//
// Rules held here, not in the widgets:
//   * direction comes from [TransactionRecord.isOutbound], the one source of
//     truth, never from the category;
//   * the cedi figure is the RECORDED one (metadata.amountGhs). When the
//     record has none but does carry the rate it was made at, the figure is
//     computed from that recorded rate, never today's. With neither the
//     figure is unknown and the screen prints "—", never 0;
//   * a status the app does not know is shown as the server wrote it, and
//     nothing is called done until the server says COMPLETED;
//   * insights are computed only from records the screen has loaded, and only
//     from completed ones.
// =============================================================================

import 'package:flutter/widgets.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/providers/transaction_history_provider.dart';

/// Shown in place of any value the server did not give.
const String kActivityUnknown = '—';

/// How a record stands, as the server told us.
enum ActivityStatus { completed, pending, failed, other }

ActivityStatus activityStatusOf(String raw) {
  switch (raw.toUpperCase()) {
    case 'COMPLETED':
    case 'SUCCESS':
    case 'SUCCESSFUL':
    case 'SETTLED':
    case 'PAID':
      return ActivityStatus.completed;
    case 'PENDING':
    case 'PROCESSING':
    case 'IN_PROGRESS':
    case 'AWAITING_CONFIRMATION':
    case 'INITIATED':
      return ActivityStatus.pending;
    case 'FAILED':
    case 'CANCELLED':
    case 'CANCELED':
    case 'REJECTED':
    case 'EXPIRED':
    case 'REVERSED':
      return ActivityStatus.failed;
    default:
      return ActivityStatus.other;
  }
}

/// A person-friendly name for a ledger type.
String activityTypeLabel(String type) {
  switch (type.toUpperCase()) {
    case 'DEPOSIT_FIAT':
      return 'Deposit';
    case 'DEPOSIT_CRYPTO':
      return 'Deposit';
    case 'WITHDRAWAL_FIAT':
      return 'Withdrawal';
    case 'WITHDRAWAL_CRYPTO':
      return 'Withdrawal';
    case 'P2P_TRADE':
      return 'Trade payout';
    case 'INTERNAL_TRANSFER':
      return 'Transfer';
    case 'AZM_REWARD':
      return 'Reward';
    case 'VAULT_DEPOSIT':
      return 'Saved to a vault';
    case 'VAULT_RELEASE':
      return 'Released from a vault';
    case 'SUSU_CONTRIBUTION':
      return 'Susu contribution';
    case 'SUSU_PAYOUT':
      return 'Susu payout';
    case 'SUSU_REFUND':
      return 'Susu refund';
    case 'SMART_ROUTE_RUN':
      return 'Smart route';
    case 'TICKET_ESCROW_FUND':
      return 'Held for a ticket';
    case 'TICKET_ESCROW_RELEASE':
      return 'Ticket payment released';
    case 'TICKET_ESCROW_REFUND':
      return 'Ticket refund';
    case 'BUSINESS_INVOICE_PAYMENT':
      return 'Payment';
    case 'BUSINESS_INVOICE_RECEIPT':
      return 'Payment received';
    default:
      final words = type.split('_');
      return words
          .map(
            (w) => w.isEmpty
                ? ''
                : w[0].toUpperCase() + w.substring(1).toLowerCase(),
          )
          .join(' ');
  }
}

IconData activityIconFor(String type, {required bool outbound}) {
  final t = type.toUpperCase();
  if (t.startsWith('DEPOSIT') || t.startsWith('WITHDRAWAL')) {
    return HugeIconsStroke.smartPhone01;
  }
  if (t.startsWith('SUSU')) return HugeIconsStroke.userGroup;
  if (t.startsWith('VAULT')) return HugeIconsStroke.piggyBank;
  if (t.startsWith('TICKET')) return HugeIconsStroke.ticket01;
  if (t == 'AZM_REWARD') return HugeIconsStroke.gift;
  if (t.startsWith('BUSINESS')) return HugeIconsStroke.store01;
  if (t == 'SMART_ROUTE_RUN' || t == 'P2P_TRADE') {
    return HugeIconsStroke.exchange01;
  }
  return outbound ? HugeIconsStroke.moneySend01 : HugeIconsStroke.moneyReceive01;
}

final NumberFormat _grouped = NumberFormat('#,##0.00');

/// "GH₵ 1,234.50", or "—" when the figure is unknown.
String cediLabel(double? ghs) =>
    ghs == null ? kActivityUnknown : 'GH\u{20B5} ${_grouped.format(ghs)}';

/// "12.34 USDC", or "—" when unknown.
String usdcLabel(double? usdc) =>
    usdc == null ? kActivityUnknown : '${_grouped.format(usdc)} USDC';

@immutable
class ActivityEntry {
  const ActivityEntry(this.record);

  final TransactionRecord record;

  bool get outbound => record.isOutbound;
  ActivityStatus get status => activityStatusOf(record.status);

  /// The recorded cedi figure, or null when it is not known.
  double? get ghs {
    final recorded = record.amountGhs;
    if (recorded > 0) return recorded;
    final rate = record.rateAtInitiation;
    if (rate > 0 && record.amountUsdc != 0) {
      return record.amountUsdc.abs() * rate;
    }
    return null;
  }

  /// The recorded dollar figure, or null when it is not known.
  double? get usdc => record.amountUsdc == 0 ? null : record.amountUsdc.abs();

  double? get feeGhs {
    // A record built from a chat ticket knows no fee: unknown, not free.
    if (record.metadata?['feeUnknown'] == true) return null;
    final rate = record.rateAtInitiation;
    if (record.feeUsdc <= 0) return 0;
    return rate > 0 ? record.feeUsdc * rate : null;
  }

  String get typeLabel => activityTypeLabel(record.rawType);

  /// Who the money went to or came from, when the record names them.
  String? get party {
    final m = record.metadata;
    for (final key in const [
      'counterparty',
      'recipientName',
      'senderName',
      'merchantName',
      'businessName',
    ]) {
      final v = m?[key]?.toString().trim();
      if (v != null && v.isNotEmpty) return v;
    }
    return null;
  }

  /// A person or business name is a face; everything else is a symbol.
  bool get hasFace => party != null && !record.rawType.startsWith('SUSU');

  String get title => party ?? typeLabel;

  /// The one quiet line under the title.
  String get subtitle {
    final provider = record.provider;
    final note = record.description;
    final parts = <String>[
      if (party != null) typeLabel,
      if (party == null && provider.isNotEmpty) provider,
      if (note.isNotEmpty && party != null) note,
    ];
    return parts.isEmpty ? typeLabel : parts.join('  \u{00B7}  ');
  }

  /// "+GH₵ 150.00" / "−GH₵ 48.00" / "—".
  String amountText({required bool cediFirst}) {
    final sign = outbound ? '\u{2212}' : '+';
    if (cediFirst) {
      final v = ghs;
      return v == null ? kActivityUnknown : '$sign${cediLabel(v)}';
    }
    final v = usdc;
    return v == null ? kActivityUnknown : '$sign${usdcLabel(v)}';
  }

  /// The money line of the other currency, for a member who chose to see it.
  String altAmountText({required bool cediFirst}) =>
      cediFirst ? usdcLabel(usdc) : cediLabel(ghs);

  /// The word shown beside a record that is not complete.
  String? get statusWord => switch (status) {
    ActivityStatus.completed => null,
    ActivityStatus.pending => 'Pending',
    ActivityStatus.failed => 'Not completed',
    ActivityStatus.other => record.status.isEmpty ? null : record.status,
  };

  /// A short reference a member can quote to support.
  String get reference {
    final ref = record.providerRef;
    if (ref != null && ref.isNotEmpty) return ref;
    final id = record.id;
    return id.length > 14 ? id.substring(0, 14) : id;
  }
}

/// One calendar day of records.
class ActivityDay {
  ActivityDay(this.day, this.entries);

  final DateTime day;
  final List<ActivityEntry> entries;

  /// Net cedi movement of the completed records of the day, or null when any
  /// completed record has no known cedi figure (an unknown stays unknown).
  double? get net {
    double sum = 0;
    var any = false;
    for (final e in entries) {
      if (e.status != ActivityStatus.completed) continue;
      final v = e.ghs;
      if (v == null) return null;
      any = true;
      sum += e.outbound ? -v : v;
    }
    return any ? sum : null;
  }
}

DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

List<ActivityDay> groupByDay(List<ActivityEntry> entries) {
  final days = <DateTime, List<ActivityEntry>>{};
  for (final e in entries) {
    days.putIfAbsent(_dayOf(e.record.createdAt.toLocal()), () => []).add(e);
  }
  final keys = days.keys.toList()..sort((a, b) => b.compareTo(a));
  return [for (final k in keys) ActivityDay(k, days[k]!)];
}

/// "Today", "Yesterday", "Monday", "3 Dec" or "3 Dec 2025".
String dayHeaderLabel(DateTime day, {DateTime? now}) {
  final today = _dayOf(now ?? DateTime.now());
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  if (diff > 1 && diff < 7) return DateFormat('EEEE').format(day);
  if (day.year == today.year) return DateFormat('d MMM').format(day);
  return DateFormat('d MMM yyyy').format(day);
}

/// What the loaded, completed records add up to this month and over the last
/// seven days. Every figure is null when no record supports it.
@immutable
class ActivityInsights {
  const ActivityInsights({
    required this.spent,
    required this.received,
    required this.weekSpend,
    required this.counted,
    required this.partial,
  });

  /// Cedi spent in the current month, or null when nothing supports it.
  final double? spent;
  final double? received;

  /// Cedi spent on each of the last seven days, oldest first; null for a day
  /// whose figures are not all known.
  final List<double?> weekSpend;

  /// How many records the figures are built from.
  final int counted;

  /// True when older records exist that the screen has not loaded, so the
  /// month's figures may be higher.
  final bool partial;

  static ActivityInsights from(
    List<ActivityEntry> entries, {
    required bool hasMore,
    DateTime? now,
  }) {
    final n = now ?? DateTime.now();
    final monthStart = DateTime(n.year, n.month);
    final today = _dayOf(n);
    double spent = 0, received = 0;
    var spentAny = false, receivedAny = false, unknownSpend = false;
    var unknownReceived = false;
    var counted = 0;
    final week = List<double>.filled(7, 0);
    final weekUnknown = List<bool>.filled(7, false);
    for (final e in entries) {
      if (e.status != ActivityStatus.completed) continue;
      final at = e.record.createdAt.toLocal();
      final v = e.ghs;
      if (!at.isBefore(monthStart)) {
        counted++;
        if (e.outbound) {
          if (v == null) {
            unknownSpend = true;
          } else {
            spent += v;
            spentAny = true;
          }
        } else {
          if (v == null) {
            unknownReceived = true;
          } else {
            received += v;
            receivedAny = true;
          }
        }
      }
      final ago = today.difference(_dayOf(at)).inDays;
      if (e.outbound && ago >= 0 && ago < 7) {
        final i = 6 - ago;
        if (v == null) {
          weekUnknown[i] = true;
        } else {
          week[i] += v;
        }
      }
    }
    return ActivityInsights(
      // A true zero is only claimed when every record is loaded and none of
      // the month's records is missing a figure; otherwise it stays unknown.
      spent: unknownSpend
          ? null
          : spentAny
          ? spent
          : (!hasMore && entries.isNotEmpty ? 0 : null),
      received: unknownReceived
          ? null
          : receivedAny
          ? received
          : (!hasMore && entries.isNotEmpty ? 0 : null),
      weekSpend: [
        for (var i = 0; i < 7; i++) weekUnknown[i] ? null : week[i],
      ],
      counted: counted,
      partial: hasMore,
    );
  }
}
