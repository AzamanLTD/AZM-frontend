// =============================================================================
// AZAMAN — DEMO: FUEL STATIONS, PUMPS AND PAYING AT THE PUMP
//
//   GET  /demo/fuel/stations           stations with prices per litre, pumps
//                                      (which are in use) and the wallet in cedi
//   POST /demo/fuel/pay                { stationId, pump, fuel, amountGhs }
//
// Demo mode only. The real server has no Fuel category yet, so these paths do
// not exist there; the real app keeps its honest "not open yet" page. Paying
// takes the cedi amount from the wallet once the call is answered and returns
// the litres at the station's price.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';

const List<Map<String, dynamic>> kDemoFuelStations = [
  {
    'id': 'fuel-1',
    'name': 'Goil Airport Residential',
    'area': 'Airport, Accra',
    'pumps': 8,
    'open': '24 hours',
    'busy': [2, 5, 6],
    'accent': '#1E9E4A',
    'prices': {'PETROL': '14.99', 'DIESEL': '15.69', 'LPG': '12.40'},
  },
  {
    'id': 'fuel-2',
    'name': 'Shell Spintex Road',
    'area': 'Spintex, Accra',
    'pumps': 6,
    'open': '05:00 to 23:00',
    'busy': [3],
    'accent': '#E8352B',
    'prices': {'PETROL': '15.09', 'DIESEL': '15.79'},
  },
  {
    'id': 'fuel-3',
    'name': 'Star Oil Adum',
    'area': 'Adum, Kumasi',
    'pumps': 4,
    'open': '06:00 to 22:00',
    'busy': [1, 4],
    'accent': '#2C6FD6',
    'prices': {'PETROL': '14.89', 'DIESEL': '15.55'},
  },
  {
    'id': 'fuel-4',
    'name': 'Total Cape Coast Road',
    'area': 'Cape Coast',
    'pumps': 4,
    'open': '24 hours',
    'busy': [2],
    'accent': '#D93A5B',
    'prices': {'PETROL': '15.19', 'DIESEL': '15.89', 'LPG': '12.60'},
  },
];

DemoReply? fuelHandler(DemoCall call) {
  if (call.method == 'GET' && call.path == '/demo/fuel/stations') {
    final w = DemoWallet.current;
    return DemoReply.ok({
      'success': true,
      'stations': kDemoFuelStations,
      'walletGhs': _walletGhs(w),
    });
  }
  if (call.method == 'POST' && call.path == '/demo/fuel/pay') {
    final st = kDemoFuelStations
        .where((s) => s['id'] == call.body['stationId'])
        .firstOrNull;
    if (st == null) {
      return DemoReply.error(404, 'Station not found.', code: 'NOT_FOUND');
    }
    final fuel = '${call.body['fuel']}';
    final price = double.tryParse('${(st['prices'] as Map)[fuel] ?? ''}');
    final amount = double.tryParse('${call.body['amountGhs']}') ?? 0;
    final pump = (call.body['pump'] as num?)?.toInt() ?? 0;
    if (price == null || pump < 1 || pump > (st['pumps'] as int)) {
      return DemoReply.error(
        400,
        'That pump does not serve this fuel.',
        code: 'INVALID_PUMP',
      );
    }
    if (amount < 10) {
      return DemoReply.error(
        400,
        'The smallest fill is GH₵ 10.',
        code: 'AMOUNT_TOO_LOW',
      );
    }
    if (((st['busy'] as List?) ?? const []).contains(pump)) {
      return DemoReply.error(
        409,
        'Pump $pump is in use. Pick another pump.',
        code: 'PUMP_BUSY',
      );
    }
    final w = DemoWallet.current;
    final cost = double.parse((amount / DemoWallet.rate).toStringAsFixed(2));
    if (cost > w.balance) {
      return DemoReply.error(
        400,
        'Not enough in your wallet.',
        code: 'INSUFFICIENT_BALANCE',
      );
    }
    w.balance = double.parse((w.balance - cost).toStringAsFixed(2));
    w.add({
      'id': w.nextId('fuel'),
      'type': 'FUEL_PAYMENT',
      'amount': amount,
      'currency': 'GHS',
      'status': 'COMPLETED',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'description': 'Fuel at ${st['name']}, pump $pump',
    });
    DemoState.instance.poke();
    return DemoReply.created({
      'success': true,
      'receipt': {
        'reference': 'FUEL-${4000 + w.entries.length}',
        'station': st['name'],
        'pump': pump,
        'fuel': fuel,
        'amountGhs': amount.toStringAsFixed(2),
        'litres': (amount / price).toStringAsFixed(2),
        'pricePerLitre': price.toStringAsFixed(2),
        'paidAt': DateTime.now().toUtc().toIso8601String(),
        'walletGhs': _walletGhs(w),
      },
    });
  }
  return null;
}

/// The wallet in cedi: the USDC balance at the session's rate, two places.
String _walletGhs(DemoWallet w) =>
    (w.balance * DemoWallet.rate).toStringAsFixed(2);
