// lib/models/fuel_board.dart
// =============================================================================
// WHAT FUEL A STATION HAS AND WHAT IT COSTS, as its own people said it.
//
// Two facts, each with its own time. A word on stock grows old: after
// [kFuelWordHours] nobody knows any more, so it reads "Not confirmed" and never
// "Available". The server decides that; it is worked out here again so a page
// that stays open grows old too.
// =============================================================================

import 'package:azaman/utils/az_money.dart';

const kFuelWordHours = 12;

enum FuelState { available, finished, notConfirmed }

class FuelLine {
  const FuelLine({
    required this.grade,
    required this.label,
    required this.unit,
    required this.saidAt,
    this.said,
    this.unconfirmedAtRead = false,
    this.price,
    this.pricedAt,
    this.saidBy,
    this.pricedBy,
  });

  /// PETROL, PREMIUM, DIESEL or LPG.
  final String grade;
  final String label;

  /// litre or kilogram.
  final String unit;
  final DateTime saidAt;

  /// The last word: there is some, or it is finished. Null when the server
  /// calls it too old to repeat and does not say what it was.
  final bool? said;

  /// Staff can still see what was said after the server has expired it.
  /// A slow phone clock must not make that old report current again.
  final bool unconfirmedAtRead;

  /// "15.50", or null when none was given.
  final String? price;
  final DateTime? pricedAt;

  /// Only the station's own people are told who.
  final String? saidBy;
  final String? pricedBy;

  static FuelLine? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final grade = '${raw['grade'] ?? ''}';
    final label = '${raw['label'] ?? ''}'.trim();
    final saidAt = DateTime.tryParse('${raw['saidAt'] ?? ''}');
    if (grade.isEmpty || label.isEmpty || saidAt == null) return null;
    final price = '${raw['priceGhs'] ?? ''}';
    final pricedAt = DateTime.tryParse('${raw['pricedAt'] ?? ''}');
    // A price without its day is not a price: nobody could say how old it is.
    final priced = RegExp(r'^\d+\.\d\d$').hasMatch(price) && pricedAt != null;
    String? name(Object? v) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty ? null : s;
    }

    return FuelLine(
      grade: grade,
      label: label,
      unit: '${raw['unit'] ?? 'litre'}',
      saidAt: saidAt,
      unconfirmedAtRead: raw['state'] == 'NOT_CONFIRMED',
      said: raw['isAvailable'] is bool
          ? raw['isAvailable'] as bool
          : switch (raw['state']) {
              'AVAILABLE' => true,
              'FINISHED' => false,
              _ => null,
            },
      price: priced ? price : null,
      pricedAt: priced ? pricedAt : null,
      saidBy: name(raw['saidBy']),
      pricedBy: name(raw['pricedBy']),
    );
  }

  /// Null when the server does not send a board; empty when nothing was said.
  static List<FuelLine>? listOf(Object? raw) =>
      raw is List ? raw.map(tryParse).nonNulls.toList() : null;

  FuelState stateAt(DateTime now) => switch (said) {
    _
        when unconfirmedAtRead ||
            now.difference(saidAt) > const Duration(hours: kFuelWordHours) =>
      FuelState.notConfirmed,
    true => FuelState.available,
    false => FuelState.finished,
    null => FuelState.notConfirmed,
  };

  /// "GH₵ 15.50", or null.
  String? get priceText => AzMoney.ghsExact(price);

  /// "Available, 20 min ago". An old word says when it was, and no more.
  String wordsAt(DateTime now) => switch (stateAt(now)) {
    FuelState.available => 'Available, ${fuelAge(saidAt, now)}',
    FuelState.finished => 'Finished, ${fuelAge(saidAt, now)}',
    FuelState.notConfirmed =>
      'Not confirmed. Last word ${fuelAge(saidAt, now)}',
  };

  /// "a litre", and the day of the price once it is older than a day.
  String priceNoteAt(DateTime now) {
    final at = pricedAt;
    final each = 'a $unit';
    return at == null || now.difference(at).inHours < 24
        ? each
        : '$each, ${fuelAge(at, now)}';
  }
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// How long ago, in words. Never in the future, whatever the phone's clock.
String fuelAge(DateTime at, DateTime now) {
  final past = now.difference(at);
  if (past.inMinutes < 1) return 'just now';
  if (past.inMinutes < 60) return '${past.inMinutes} min ago';
  if (past.inHours < 24) {
    return past.inHours == 1 ? '1 hour ago' : '${past.inHours} hours ago';
  }
  if (past.inDays == 1) return 'yesterday';
  if (past.inDays < 7) return '${past.inDays} days ago';
  // Ghana's day, whatever zone the phone is in.
  final day = at.toUtc();
  return '${day.day} ${_months[day.month - 1]}';
}
