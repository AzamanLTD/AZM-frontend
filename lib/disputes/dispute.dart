// One dispute, as one of its two sides sees it (GET /escrow/dispute/:id).

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';

enum DisputeAbout { order, reservation, trip, table, agreement }

enum DisputeOutcome { refunded, paidOut, split }

@immutable
class Dispute {
  const Dispute({
    required this.id,
    required this.about,
    required this.aboutId,
    required this.reference,
    required this.businessName,
    required this.decided,
    required this.iPaid,
    required this.openedByMe,
    required this.reason,
    required this.openedAt,
    required this.decidedAt,
    required this.outcome,
    required this.payerPercent,
    required this.payeePercent,
    required this.amountGhs,
  });

  factory Dispute.fromJson(Map<String, dynamic> json) {
    final about = json['about'];
    final of = about is Map ? about : const {};
    return Dispute(
      id: '${json['id']}',
      about: switch (of['kind']) {
        'ORDER' => DisputeAbout.order,
        'RESERVATION' => DisputeAbout.reservation,
        'TRIP' => DisputeAbout.trip,
        'TABLE' => DisputeAbout.table,
        _ => DisputeAbout.agreement,
      },
      aboutId: _text(of['id']),
      reference: _text(of['reference']),
      businessName: _text(of['businessName']),
      decided: json['state'] == 'DECIDED',
      iPaid: json['side'] == 'PAYER',
      openedByMe: json['openedByMe'] == true,
      reason: _text(json['reason']),
      openedAt: _time(json['openedAt']),
      decidedAt: _time(json['decidedAt']),
      outcome: switch (json['outcome']) {
        'REFUNDED' => DisputeOutcome.refunded,
        'PAID_OUT' => DisputeOutcome.paidOut,
        'SPLIT' => DisputeOutcome.split,
        _ => null,
      },
      payerPercent: json['payerPercent'] as num?,
      payeePercent: json['payeePercent'] as num?,
      amountGhs: _text(json['amountGhs']),
    );
  }

  final String id;
  final DisputeAbout about;
  final String? aboutId;

  /// The number the person knows it by, such as an order number.
  final String? reference;
  final String? businessName;
  final bool decided;

  /// The reader is the one who paid; otherwise the money was for them.
  final bool iPaid;
  final bool openedByMe;

  /// Only ever the reader's own words.
  final String? reason;
  final DateTime? openedAt;
  final DateTime? decidedAt;
  final DisputeOutcome? outcome;
  final num? payerPercent;
  final num? payeePercent;

  /// Exact cedis, or null when the server does not say.
  final String? amountGhs;

  static String? _text(Object? value) {
    final said = value?.toString().trim() ?? '';
    return said.isEmpty ? null : said;
  }

  static DateTime? _time(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toLocal() : null;
}

/// The dispute, or null when the server has none this person may read.
final disputeProvider = FutureProvider.autoDispose.family<Dispute?, String>((
  ref,
  id,
) async {
  try {
    final res = await ref
        .read(apiClientProvider)
        .get('/escrow/dispute/${Uri.encodeComponent(id)}');
    final body = jsonDecode(res.body);
    final dispute = body is Map ? body['dispute'] : null;
    if (dispute is! Map) throw const FormatException('No dispute in answer');
    return Dispute.fromJson(Map<String, dynamic>.from(dispute));
  } on ApiException catch (error) {
    if (error.statusCode == 404) return null;
    rethrow;
  }
});
