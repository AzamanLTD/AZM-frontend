import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';

typedef FuelMeterKey = ({String business, String station, String grade});

String? meterName(String input) {
  final value = input.trim().replaceAll(RegExp(' +'), ' ');
  if (!RegExp(r'^[A-Za-z0-9 ._-]{1,24}$').hasMatch(value) ||
      !RegExp('[A-Za-z0-9]').hasMatch(value)) {
    return null;
  }
  return value.toUpperCase();
}

/// Thousandths of the grade's unit, without floating point conversion.
int? meterValue(String input) {
  final match = RegExp(r'^(\d{1,9})(?:\.(\d{1,3}))?$').firstMatch(input.trim());
  return match == null
      ? null
      : int.parse('${match[1]}${(match[2] ?? '').padRight(3, '0')}');
}

String meterText(int value) =>
    '${value ~/ 1000}.${(value % 1000).toString().padLeft(3, '0')}';

class ManualFuelReading {
  const ManualFuelReading._(
    this.id,
    this.meter,
    this.opening,
    this.openedAt,
    this.closing,
    this.closedAt,
    this.price,
  );
  final String id, meter;
  final int opening;
  final DateTime openedAt;
  final int? closing;
  final DateTime? closedAt;
  final String? price;

  int? get dispensed => closing == null ? null : closing! - opening;

  factory ManualFuelReading.read(FuelMeterKey key, Json row) {
    const invalid = FormatException(
      'The station reading could not be verified.',
    );
    int amount(Object? raw) {
      if (raw is! String || !RegExp(r'^\d{1,9}\.\d{3}$').hasMatch(raw)) {
        throw invalid;
      }
      return meterValue(raw)!;
    }

    final id = readText(row['id']);
    final meter = row['meter'];
    final opened = readTime(row['openedAt']);
    final closed = readTime(row['closedAt']);
    final opening = amount(row['opening']);
    final closing = row['closing'] == null ? null : amount(row['closing']);
    final price = row['priceGhs'];
    if (id == null ||
        row['locationId'] != key.station ||
        row['grade'] != key.grade ||
        meter is! String ||
        meterName(meter) == null ||
        opened == null ||
        (price != null &&
            (price is! String ||
                !RegExp(r'^\d{1,6}\.\d{2}$').hasMatch(price) ||
                pesewasOf(price)! <= 0)) ||
        (closing == null &&
            (row['closedAt'] != null || row['dispensed'] != null)) ||
        (closing != null &&
            (closed == null ||
                closed.isBefore(opened) ||
                closing < opening ||
                amount(row['dispensed']) != closing - opening))) {
      throw invalid;
    }
    return ManualFuelReading._(
      id,
      meter,
      opening,
      opened,
      closing,
      closed,
      price as String?,
    );
  }
}

String _path(FuelMeterKey key) =>
    '/business-os/fuel/stations/${inPath(key.station)}/grades/${inPath(key.grade)}/readings';

/// Only an explicit confirmation for this station and meter can end a retry.
class FuelReadingRequest {
  const FuelReadingRequest(
    this.requestId,
    this.meter,
    this.amount,
    this.previous,
  );
  final String requestId, meter;
  final int amount;
  final ManualFuelReading? previous;

  Future<void> send(BusinessApi api, FuelMeterKey key) async {
    final start = previous;
    final path = _path(key);
    final answer = await api.post(
      start == null ? path : '$path/${inPath(start.id)}/close',
      {
        'requestId': requestId,
        if (start == null) ...{
          'meter': meter,
          'opening': meterText(amount),
        } else ...{
          'closing': meterText(amount),
          'expectedOpening': meterText(start.opening),
        },
      },
      requestId,
    );
    final saved = ManualFuelReading.read(key, readMap(answer['reading']));
    if (answer['success'] != true ||
        meterName(saved.meter)?.toLowerCase() != meter.toLowerCase() ||
        saved.opening != (start?.opening ?? amount) ||
        (start != null &&
            (saved.id != start.id ||
                saved.closing != amount ||
                saved.price != start.price ||
                saved.openedAt != start.openedAt))) {
      throw const FormatException('The saved reading did not match.');
    }
  }
}

/// A board refresh rechecks both the station assignment and the meter list.
/// A removed grade can have an open reading that still needs to be closed.
final fuelReadingsProvider = FutureProvider.autoDispose
    .family<List<ManualFuelReading>, FuelMeterKey>((ref, key) async {
      final boards = ref.watch(visibleFuelBoardProvider(key.business));
      final board = boards.asData?.value;
      if (boards.isLoading ||
          board == null ||
          !board.stops.any((s) => s.id == key.station) ||
          !board.grades.any((g) => g.id == key.grade)) {
        throw const FormatException('Check your station access.');
      }
      final api = BusinessApi(ref.watch(apiClientProvider), key.business);
      final body = await api.read(_path(key));
      final rows = body['readings'];
      if (body['success'] != true || rows is! List) {
        throw const FormatException('The meter readings did not load.');
      }
      final ids = <String>{};
      return rows.map((row) {
        final reading = ManualFuelReading.read(key, readMap(row));
        if (!ids.add(reading.id)) {
          throw const FormatException('Duplicate reading.');
        }
        return reading;
      }).toList();
    });
