// lib/work/fuel/fuel_data.dart
// =============================================================================
// FUEL on a pump attendant's phone (Work mode).
//
// DEMO ONLY, against a PROPOSED contract. The backend has no fuel permission
// keys, no FuelSale state machine and no station routes (see the mocks'
// README). The contract is at the top of lib/demo/handlers/
// work_fuel_handlers.dart. A real workplace shows fuel_station_section.dart
// instead. A server that grants these rights but lacks the routes answers 404
// and the screens say so; nothing is invented, and nothing is ever shown as
// paid before the server says so.
//
// Rules kept here: a grade with no price shows "—" and cannot be sold; a
// pump request can be authorised only after the provider has confirmed the
// payment; one idempotency key per walk-in sale; a shift close is "sent for
// approval", and "Closed" appears only after a supervisor approves it.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/shop/shop_data.dart' show pesewasOf, ghsText;

String fuelErrorText(Object e, {String fallback = 'That did not work.'}) {
  if (e is ApiException) {
    if (e.statusCode == 404 && (e.code == null || e.code == 'NOT_FOUND')) {
      return 'This station’s server does not do that yet. Nothing was sold.';
    }
    final m = e.message.trim();
    return m.isEmpty ? fallback : m;
  }
  return 'Not reachable. Nothing was sold.';
}

String gradeName(String g) =>
    g.isEmpty ? '—' : '${g[0]}${g.substring(1).toLowerCase()}';

/// "15.40" from a price, "—" when the server gave none.
String priceText(int? pesewas) =>
    pesewas == null ? '—' : ghsText(pesewas).replaceFirst('GH₵ ', '');

class FuelPump {
  const FuelPump({
    required this.n,
    required this.grade,
    required this.state,
    required this.mine,
    this.customer,
    this.amount,
    this.preset,
    this.lastSale,
    this.attendant,
    this.requestId,
  });
  final int n;
  final String grade;

  /// IDLE, ASKING, PUMPING or NOT_MINE.
  final String state;
  final bool mine;
  final String? customer, preset, lastSale, attendant, requestId;
  final int? amount;

  factory FuelPump.fromJson(Map<String, dynamic> j) => FuelPump(
    n: (j['n'] as num?)?.toInt() ?? 0,
    grade: '${j['grade']}',
    state: '${j['state']}',
    mine: j['mine'] == true,
    customer: j['customer']?.toString(),
    amount: pesewasOf(j['amount']?.toString()),
    preset: j['preset']?.toString(),
    lastSale: j['lastSale']?.toString(),
    attendant: j['attendant']?.toString(),
    requestId: j['requestId']?.toString(),
  );
}

class FuelStation {
  const FuelStation(this.name, this.prices, this.pumps);
  final String name;
  final Map<String, int?> prices;
  final List<FuelPump> pumps;
  int get asking => pumps.where((p) => p.state == 'ASKING').length;
}

class PumpRequest {
  const PumpRequest({
    required this.id,
    required this.status,
    required this.pump,
    required this.grade,
    required this.customer,
    required this.vehicle,
    required this.amount,
    required this.price,
    required this.litres,
    required this.paid,
  });
  final String id, status, grade, customer, vehicle;
  final int pump;
  final int? amount, price;
  final String? litres;
  final bool paid;

  factory PumpRequest.fromJson(Map<String, dynamic> j) {
    final pay = j['payment'] is Map ? j['payment'] as Map : const {};
    return PumpRequest(
      id: '${j['id']}',
      status: '${j['status']}',
      pump: (j['pump'] as num?)?.toInt() ?? 0,
      grade: '${j['grade']}',
      customer: '${j['customer'] ?? '—'}',
      vehicle: '${j['vehicle'] ?? '—'}',
      amount: pesewasOf(j['amount']?.toString()),
      price: pesewasOf(j['pricePerLitre']?.toString()),
      litres: j['litres']?.toString(),
      paid: '${pay['status']}' == 'PAID',
    );
  }
}

class FuelSale {
  const FuelSale({
    required this.id,
    required this.status,
    required this.method,
    required this.pump,
    required this.grade,
    required this.amount,
    required this.litres,
  });
  final String id, status, method, grade;
  final int pump;
  final int? amount;
  final String? litres;
  bool get waiting => status == 'WAITING';
  bool get paid => status == 'PAID';

  factory FuelSale.fromJson(Map<String, dynamic> j) => FuelSale(
    id: '${j['id']}',
    status: '${j['status']}',
    method: '${j['method']}',
    pump: (j['pump'] as num?)?.toInt() ?? 0,
    grade: '${j['grade']}',
    amount: pesewasOf(j['amount']?.toString()),
    litres: j['litres']?.toString(),
  );
}

class MeterReading {
  const MeterReading(
    this.pump,
    this.opening,
    this.closing,
    this.sold,
    this.difference,
  );
  final int pump;
  final String opening;
  final String? closing, sold, difference;
}

class FuelShift {
  const FuelShift({
    required this.sales,
    required this.total,
    required this.momo,
    required this.cash,
    required this.status,
    required this.pumps,
    required this.readings,
  });
  final int? sales, total, momo, cash;
  final String status; // OPEN, PENDING_APPROVAL, CLOSED
  final List<int> pumps;
  final List<MeterReading> readings;

  factory FuelShift.fromJson(Map<String, dynamic> j) => FuelShift(
    sales: (j['sales'] as num?)?.toInt(),
    total: pesewasOf(j['total']?.toString()),
    momo: pesewasOf(j['momo']?.toString()),
    cash: pesewasOf(j['cash']?.toString()),
    status: '${j['status']}',
    pumps: [
      for (final p in (j['pumps'] as List? ?? const [])) (p as num).toInt(),
    ],
    readings: [
      for (final r in (j['readings'] as List? ?? const []))
        if (r is Map)
          MeterReading(
            (r['pump'] as num).toInt(),
            '${r['opening']}',
            r['closing']?.toString(),
            r['soldLitres']?.toString(),
            r['difference']?.toString(),
          ),
    ],
  );
}

class FuelService {
  FuelService(this._api);
  final ApiClient _api;

  Map<String, dynamic> _map(String body) {
    final d = jsonDecode(body);
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  Future<FuelStation> station() async {
    final b = _map((await _api.get('/business-os/fuel/station')).body);
    final s = Map<String, dynamic>.from(b['station'] as Map);
    final pr = s['prices'] is Map ? s['prices'] as Map : const {};
    return FuelStation(
      '${s['name'] ?? '—'}',
      {for (final e in pr.entries) '${e.key}': pesewasOf(e.value?.toString())},
      [
        for (final p in (s['pumps'] as List? ?? const []))
          if (p is Map) FuelPump.fromJson(Map<String, dynamic>.from(p)),
      ],
    );
  }

  Future<PumpRequest> request(String id) async => PumpRequest.fromJson(
    Map<String, dynamic>.from(
      _map((await _api.get('/business-os/fuel/requests/$id')).body)['request']
          as Map,
    ),
  );

  Future<void> authorise(String id) async {
    await _api.post('/business-os/fuel/requests/$id/authorise', {});
  }

  Future<void> decline(String id) async {
    await _api.post('/business-os/fuel/requests/$id/decline', {});
  }

  Future<FuelSale> sell({
    required int pump,
    required String grade,
    required String amount,
    required String method,
    required String phone,
    required String key,
  }) async {
    final res = await _api.post('/business-os/fuel/sales', {
      'pump': pump,
      'grade': grade,
      'amount': amount,
      'method': method,
      'phone': phone,
      'idempotencyKey': key,
    });
    return FuelSale.fromJson(
      Map<String, dynamic>.from(_map(res.body)['sale'] as Map),
    );
  }

  Future<FuelSale> sale(String id) async => FuelSale.fromJson(
    Map<String, dynamic>.from(
      _map((await _api.get('/business-os/fuel/sales/$id')).body)['sale'] as Map,
    ),
  );

  Future<void> cancelSale(String id) async {
    await _api.post('/business-os/fuel/sales/$id/cancel', {});
  }

  Future<FuelShift> shift() async => FuelShift.fromJson(
    Map<String, dynamic>.from(
      _map((await _api.get('/business-os/fuel/shift')).body)['shift'] as Map,
    ),
  );

  Future<void> reading(int pump, String closing) async {
    await _api.post('/business-os/fuel/shift/readings', {
      'pump': pump,
      'closing': closing,
    });
  }

  Future<void> closeShift() async {
    await _api.post('/business-os/fuel/shift/close', {});
  }
}

final fuelServiceProvider = Provider<FuelService>(
  (ref) => FuelService(ref.watch(apiClientProvider)),
);

final fuelStationProvider = FutureProvider.autoDispose<FuelStation>(
  (ref) => ref.watch(fuelServiceProvider).station(),
);

final fuelShiftProvider = FutureProvider.autoDispose<FuelShift>(
  (ref) => ref.watch(fuelServiceProvider).shift(),
);
