// =============================================================================
// FUEL: the shapes the Fuel flow reads, and the arithmetic it shows.
//
// A station, its pumps (free or in use) and its grades with a price per litre
// come from the server. Anything the server did not say is null and shows as
// "—", never 0. The litres figure here is only an ESTIMATE for the dial and the
// grade cards; the figure that counts is the one on the server's receipt.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/utils/az_money.dart';

/// The smallest fill the station accepts (the server refuses less).
const double kFuelMinFillGhs = 10;

/// The largest fill the dial offers in one go.
const double kFuelMaxFillGhs = 500;

/// One fuel grade at one station.
class FuelGrade {
  const FuelGrade({required this.code, required this.pricePerLitre});

  /// The server's code: PETROL, DIESEL or LPG.
  final String code;

  /// Cedi per litre, or null when the server gave none.
  final double? pricePerLitre;

  String get label => switch (code) {
    'PETROL' => 'Petrol',
    'DIESEL' => 'Diesel',
    'LPG' => 'LPG',
    _ => code.isEmpty ? '—' : code[0] + code.substring(1).toLowerCase(),
  };

  /// The colour of the nozzle handle for this grade.
  Color get color => switch (code) {
    'PETROL' => const Color(0xFF3DDC84),
    'DIESEL' => const Color(0xFFFFC53D),
    'LPG' => const Color(0xFF5BC0FF),
    _ => const Color(0xFFFFFFFF),
  };

  /// "GH₵ 14.99", or "—" when the price is unknown.
  String get priceText =>
      pricePerLitre == null ? '—' : AzMoney.ghs(pricePerLitre!);
}

enum FuelPumpState { free, busy }

class FuelStation {
  const FuelStation({
    required this.id,
    required this.name,
    required this.area,
    required this.hours,
    required this.pumpCount,
    required this.busyPumps,
    required this.grades,
    required this.accent,
  });

  final String id;
  final String name;
  final String area;
  final String hours;
  final int pumpCount;
  final Set<int> busyPumps;
  final List<FuelGrade> grades;

  /// The forecourt's own colour (its canopy fascia and its pylon).
  final Color accent;

  factory FuelStation.fromJson(Map<String, dynamic> j) {
    final prices = (j['prices'] is Map)
        ? (j['prices'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    return FuelStation(
      id: '${j['id'] ?? ''}',
      name: _text(j['name']),
      area: _text(j['area']),
      hours: _text(j['open']),
      pumpCount: (j['pumps'] as num?)?.toInt() ?? 0,
      busyPumps: {
        if (j['busy'] is List)
          for (final b in j['busy'] as List)
            if (b is num) b.toInt(),
      },
      grades: [
        for (final e in prices.entries)
          FuelGrade(code: e.key, pricePerLitre: double.tryParse('${e.value}')),
      ],
      accent: _hex(j['accent']) ?? const Color(0xFFE0A100),
    );
  }

  FuelPumpState pumpState(int n) =>
      busyPumps.contains(n) ? FuelPumpState.busy : FuelPumpState.free;

  int get freePumps {
    var free = 0;
    for (var p = 1; p <= pumpCount; p++) {
      if (!busyPumps.contains(p)) free++;
    }
    return free;
  }

  /// "5 of 8 pumps free", or "—" when the station reports no pumps.
  String get pumpsText =>
      pumpCount <= 0 ? '—' : '$freePumps of $pumpCount pumps free';

  FuelGrade? grade(String code) {
    for (final g in grades) {
      if (g.code == code) return g;
    }
    return null;
  }

  static String _text(Object? v) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? '—' : s;
  }

  static Color? _hex(Object? v) {
    final s = '$v'.replaceAll('#', '');
    if (s.length != 6) return null;
    final n = int.tryParse(s, radix: 16);
    return n == null ? null : Color(0xFF000000 | n);
  }
}

/// The litres a cedi [amount] buys at [pricePerLitre], or null when the price
/// is unknown or not above zero.
double? fuelLitres(double amount, double? pricePerLitre) {
  if (pricePerLitre == null || pricePerLitre <= 0) return null;
  return amount / pricePerLitre;
}

/// "6.67 L", or "— L" when it cannot be worked out.
String fuelLitresText(double? litres) =>
    litres == null ? '— L' : '${litres.toStringAsFixed(2)} L';

/// What the server confirmed. Only built from its answer.
class FuelReceipt {
  const FuelReceipt({
    required this.reference,
    required this.station,
    required this.pump,
    required this.fuel,
    required this.amountGhs,
    required this.litres,
    required this.pricePerLitre,
    required this.paidAt,
    required this.walletGhs,
  });

  final String reference;
  final String station;
  final int? pump;
  final String fuel;
  final double? amountGhs;
  final double? litres;
  final double? pricePerLitre;
  final DateTime? paidAt;

  /// What is left in the wallet, in cedi, when the server said.
  final double? walletGhs;

  factory FuelReceipt.fromJson(Map<String, dynamic> j) => FuelReceipt(
    reference: FuelStation._text(j['reference']),
    station: FuelStation._text(j['station']),
    pump: (j['pump'] as num?)?.toInt(),
    fuel: '${j['fuel'] ?? ''}',
    amountGhs: double.tryParse('${j['amountGhs']}'),
    litres: double.tryParse('${j['litres']}'),
    pricePerLitre: double.tryParse('${j['pricePerLitre']}'),
    paidAt: DateTime.tryParse('${j['paidAt']}')?.toLocal(),
    walletGhs: double.tryParse('${j['walletGhs']}'),
  );
}
