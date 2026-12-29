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

  FuelLine? line(String grade) =>
      board.where((entry) => entry.grade == grade).firstOrNull;

  bool confirmsPrice(String grade, String? cedis) {
    final current = line(grade);
    if (current == null) return false;
    if (cedis == null) return current.price == null;
    return current.price != null &&
        pesewasOf(current.price) == pesewasOf(cedis);
  }

  // Unlike a public preview, the editable board must not silently drop a
  // damaged row. That could look like confirmation of a removal.
  factory FuelStop.fromJson(Json j) {
    final raw = j['board'];
    final board = FuelLine.listOf(raw);
    if (raw is! List ||
        board == null ||
        board.length != raw.length ||
        board.map((line) => line.grade).toSet().length != board.length) {
      throw const FormatException('Check the latest fuel board.');
    }
    for (final (index, line) in board.indexed) {
      final row = raw[index] as Map;
      if (row['isAvailable'] is! bool ||
          (line.price != null &&
              (line.price!.length > 9 || pesewasOf(line.price)! <= 0)) ||
          (line.price == null &&
              (row['priceGhs'] != null || row['pricedAt'] != null))) {
        throw const FormatException('Check the latest fuel board.');
      }
    }
    return FuelStop(
      id: readText(j['id']) ?? '',
      label: readText(j['label']) ?? '—',
      address: [
        readText(j['address']),
        readText(j['city']),
      ].nonNulls.toSet().join(', '),
      board: board,
    );
  }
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

  Set<String> selling(String grade) => {
    for (final station in stops)
      if (station.board.any((line) => line.grade == grade)) station.id,
  };

  /// An editor can outlive both a station assignment and a grade listing.
  bool allows(
    String stop, {
    String? grade,
    bool adding = false,
    Set<String>? bulk,
  }) {
    final station = stops.where((s) => s.id == stop).firstOrNull;
    if (station == null || stop.isEmpty) return false;
    if (grade == null) return station.board.isNotEmpty && bulk == null;
    if (grade.isEmpty || !grades.any((g) => g.id == grade)) return false;
    if (station.board.any((line) => line.grade == grade) == adding) {
      return false;
    }
    if (bulk == null) return true;
    final current = selling(grade);
    return everyStation &&
        current.length > 1 &&
        current.length == bulk.length &&
        current.containsAll(bulk);
  }

  FuelBoards withStop(FuelStop now) => FuelBoards(
    grades: grades,
    everyStation: everyStation,
    stops: [for (final s in stops) s.id == now.id ? now : s],
  );

  factory FuelBoards.fromJson(Json j) {
    final raw = j['stations'];
    final stops = readList(raw, FuelStop.fromJson);
    if (raw is! List ||
        stops.length != raw.length ||
        stops.any((s) => s.id.isEmpty) ||
        stops.map((s) => s.id).toSet().length != stops.length) {
      throw const FormatException('Check the latest station list.');
    }
    return FuelBoards(
      grades: [
        for (final g in readList(j['grades'], (g) => g))
          (
            id: readText(g['id']) ?? '',
            label: readText(g['label']) ?? '',
            unit: readText(g['unit']) ?? 'litre',
          ),
      ],
      stops: stops,
      everyStation: j['everyStation'] == true,
    );
  }
}

class FuelBoardNotifier
    extends AutoDisposeFamilyAsyncNotifier<FuelBoards, String> {
  late BusinessApi _api;
  bool _readable = false;
  Object? _generation;

  bool _refused(ApiException e) =>
      e is! SessionUnconfirmedException &&
      const {401, 403, 404, 410}.contains(e.statusCode);

  @override
  Future<FuelBoards> build(String arg) async {
    _api = BusinessApi(ref.watch(apiClientProvider), arg);
    final generation = _generation = Object();
    ref.onDispose(() => _generation = null);
    try {
      final data = await _api.read('/business-os/fuel/stations');
      final boards = FuelBoards.fromJson(data);
      if (_generation == generation) _readable = true;
      return boards;
    } on ApiException catch (e) {
      if (_generation == generation && _refused(e)) _readable = false;
      rethrow;
    }
  }

  Future<T> _write<T>(
    String stop,
    Future<T> Function() send, {
    String? grade,
    bool adding = false,
    Set<String>? bulk,
  }) async {
    final generation = _generation;
    final boards = state.valueOrNull;
    if (!_readable ||
        generation == null ||
        state.isLoading ||
        boards == null ||
        !boards.allows(stop, grade: grade, adding: adding, bulk: bulk)) {
      throw const FormatException('Check your station access and try again.');
    }
    try {
      final answer = await send();
      if (_generation != generation || !identical(boards, state.valueOrNull)) {
        throw const FormatException(
          'The board changed. Check the latest prices.',
        );
      }
      return answer;
    } on ApiException catch (e) {
      // A single station can be lost while others remain. Read the new scope.
      if (_generation == generation &&
          (_refused(e) ||
              ((bulk != null || grade == null) && e.statusCode == 409))) {
        _readable = false;
        ref.invalidateSelf();
      }
      rethrow;
    }
  }

  String _at(String stop, [String more = '']) =>
      '/business-os/fuel/stations/${inPath(stop)}$more';

  void _take(
    String expected,
    Json answer,
    bool Function(FuelStop before, FuelStop after) confirmed,
  ) {
    final now = state.valueOrNull;
    try {
      final station = readMap(answer['station']);
      final after = FuelStop.fromJson(station);
      if (!_readable ||
          now == null ||
          after.id != expected ||
          !confirmed(now.stops.firstWhere((s) => s.id == expected), after)) {
        throw const FormatException(
          'The station changed. Check the latest board.',
        );
      }
      state = AsyncData(now.withStop(after));
    } on FormatException {
      _readable = false;
      ref.invalidateSelf();
      rethrow;
    }
  }

  /// There is some, or it is finished. The price is left as it is.
  Future<void> say(
    String stop,
    String grade, {
    required bool have,
    bool adding = false,
  }) async => _take(
    stop,
    await _write(
      stop,
      () => _api.put(_at(stop, '/grades/${inPath(grade)}'), {
        'isAvailable': have,
      }),
      grade: grade,
      adding: adding,
    ),
    (_, after) => after.line(grade)?.said == have,
  );

  /// A price alone. Null takes it off.
  Future<void> price(String stop, String grade, String? cedis) async => _take(
    stop,
    await _write(
      stop,
      () =>
          _api.put(_at(stop, '/grades/${inPath(grade)}'), {'priceGhs': cedis}),
      grade: grade,
    ),
    (_, after) => after.confirmsPrice(grade, cedis),
  );

  /// The same price at every station that sells it.
  Future<void> priceEverywhere(
    String stop,
    String grade,
    String cedis,
    Set<String> stations,
  ) async {
    final answer = await _write(
      stop,
      () => _api.put('/business-os/fuel/grades/${inPath(grade)}/price', {
        'priceGhs': cedis,
        'expectedStationIds': stations.toList()..sort(),
      }),
      grade: grade,
      bulk: stations,
    );
    ref.invalidateSelf();
    final refreshed = await future;
    if (answer['changed'] != stations.length ||
        !refreshed.allows(stop, grade: grade, bulk: stations) ||
        refreshed.stops.any(
          (s) => stations.contains(s.id) && !s.confirmsPrice(grade, cedis),
        )) {
      throw const FormatException(
        'The stations changed. Check the latest prices.',
      );
    }
  }

  Future<void> stillRight(String stop) async => _take(
    stop,
    await _write(stop, () {
      final reviewed = state.requireValue.stops.singleWhere(
        (s) => s.id == stop,
      );
      return _api.post(_at(stop, '/still-right'), {
        'expectedBoard': [
          for (final line in reviewed.board)
            {
              'grade': line.grade,
              'isAvailable': line.said,
              'priceGhs': line.price,
            },
        ],
      });
    }),
    (before, after) =>
        before.board.length == after.board.length &&
        before.board.every((line) {
          final latest = after.line(line.grade);
          return latest != null &&
              latest.said == line.said &&
              latest.price == line.price &&
              !latest.saidAt.isBefore(line.saidAt);
        }),
  );

  /// This station does not sell it. A delete answers with no board, so the
  /// board is read again.
  Future<void> drop(String stop, String grade) async {
    await _write(
      stop,
      () => _api.remove(_at(stop, '/grades/${inPath(grade)}')),
      grade: grade,
    );
    ref.invalidateSelf();
    final refreshed = await future;
    if (!refreshed.allows(stop, grade: grade, adding: true)) {
      throw const FormatException('Check whether the grade was removed.');
    }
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
