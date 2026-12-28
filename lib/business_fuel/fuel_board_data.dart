// lib/business_fuel/fuel_board_data.dart
// =============================================================================
// THE FUEL BOARD FOR THE PEOPLE AT THE STATION (server: routes/
// businessOSFuelRoutes.js, right fuel.board.manage). Every change answers with
// the station as it now stands, and only that is shown.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:azaman/services/api_client.dart';

const kFuelBoardRight = 'fuel.board.manage';

typedef FuelGrade = ({String id, String label, String unit});

class FuelStop {
  const FuelStop({
    required this.id,
    required this.label,
    required this.address,
    required this.board,
  });

  final String id;
  final String label;
  final String address;
  final List<FuelLine> board;

  /// The word nobody repeated for longest; null when nothing was said.
  DateTime? get oldest => board.isEmpty
      ? null
      : board.map((l) => l.saidAt).reduce((a, b) => a.isBefore(b) ? a : b);

  factory FuelStop.fromJson(Json j) => FuelStop(
    id: readText(j['id']) ?? '',
    label: readText(j['label']) ?? '—',
    address: [
      readText(j['address']),
      readText(j['city']),
    ].nonNulls.toSet().join(', '),
    board: FuelLine.listOf(j['board']) ?? const [],
  );
}

class FuelBoards {
  const FuelBoards({
    required this.grades,
    required this.stops,
    required this.everyStation,
  });

  final List<FuelGrade> grades;

  /// The one nobody spoke about longest first, as the server sent them. The
  /// order holds while somebody is tapping.
  final List<FuelStop> stops;

  /// One price for all of them is theirs to set.
  final bool everyStation;

  FuelBoards withStop(FuelStop now) => FuelBoards(
    grades: grades,
    everyStation: everyStation,
    stops: [for (final s in stops) s.id == now.id ? now : s],
  );

  factory FuelBoards.fromJson(Json j) => FuelBoards(
    grades: [
      for (final g in readList(j['grades'], (g) => g))
        (
          id: readText(g['id']) ?? '',
          label: readText(g['label']) ?? '',
          unit: readText(g['unit']) ?? 'litre',
        ),
    ],
    stops: readList(j['stations'], FuelStop.fromJson),
    everyStation: j['everyStation'] == true,
  );
}

class FuelBoardNotifier
    extends AutoDisposeFamilyAsyncNotifier<FuelBoards, String> {
  late BusinessApi _api;
  bool _readable = false;

  bool _refused(ApiException e) =>
      e is! SessionUnconfirmedException &&
      const {401, 403, 404, 410}.contains(e.statusCode);

  @override
  Future<FuelBoards> build(String arg) async {
    _api = BusinessApi(ref.watch(apiClientProvider), arg);
    var current = true;
    ref.onDispose(() => current = false);
    try {
      final data = await _api.read('/business-os/fuel/stations');
      final boards = FuelBoards.fromJson(data);
      if (current) _readable = true;
      return boards;
    } on ApiException catch (e) {
      if (current && _refused(e)) _readable = false;
      rethrow;
    }
  }

  Future<T> _write<T>(String? stop, Future<T> Function() send) async {
    final boards = state.valueOrNull;
    if (!_readable ||
        boards == null ||
        !(stop == null
            ? boards.everyStation
            : boards.stops.any((s) => s.id == stop))) {
      throw const FormatException('Check your station access and try again.');
    }
    try {
      return await send();
    } on ApiException catch (e) {
      // A single station can be lost while others remain. Read the new scope.
      if (_refused(e)) {
        _readable = false;
        ref.invalidateSelf();
      }
      rethrow;
    }
  }

  String _at(String stop, [String more = '']) =>
      '/business-os/fuel/stations/${inPath(stop)}$more';

  void _take(Json answer) {
    final now = state.valueOrNull;
    final stop = readMap(answer['station']);
    if (!_readable) return;
    if (now == null || readText(stop['id']) == null) {
      ref.invalidateSelf();
      return;
    }
    state = AsyncData(now.withStop(FuelStop.fromJson(stop)));
  }

  /// There is some, or it is finished. The price is left as it is.
  Future<void> say(String stop, String grade, {required bool have}) async =>
      _take(
        await _write(
          stop,
          () => _api.put(_at(stop, '/grades/${inPath(grade)}'), {
            'isAvailable': have,
          }),
        ),
      );

  /// A price alone. Null takes it off.
  Future<void> price(String stop, String grade, String? cedis) async => _take(
    await _write(
      stop,
      () =>
          _api.put(_at(stop, '/grades/${inPath(grade)}'), {'priceGhs': cedis}),
    ),
  );

  /// The same price at every station that sells it.
  Future<void> priceEverywhere(String grade, String cedis) async {
    await _write(
      null,
      () => _api.put('/business-os/fuel/grades/${inPath(grade)}/price', {
        'priceGhs': cedis,
      }),
    );
    ref.invalidateSelf();
    await future;
  }

  Future<void> stillRight(String stop) async =>
      _take(await _write(stop, () => _api.post(_at(stop, '/still-right'))));

  /// This station does not sell it. A delete answers with no board, so the
  /// board is read again.
  Future<void> drop(String stop, String grade) async {
    await _write(
      stop,
      () => _api.remove(_at(stop, '/grades/${inPath(grade)}')),
    );
    ref.invalidateSelf();
    await future;
  }
}

final fuelBoardProvider = AsyncNotifierProvider.autoDispose
    .family<FuelBoardNotifier, FuelBoards, String>(FuelBoardNotifier.new);

/// Riverpod normally retains the previous data even across successive errors.
/// After a refusal, only another successful read can expose a station again.
final visibleFuelBoardProvider = Provider.autoDispose
    .family<AsyncValue<FuelBoards>, String>((ref, id) {
      final provider = fuelBoardProvider(id);
      final read = ref.watch(provider);
      return ref.watch(provider.notifier)._readable
          ? read
          : read.unwrapPrevious();
    });
