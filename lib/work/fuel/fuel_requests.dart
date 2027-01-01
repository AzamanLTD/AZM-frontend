import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/marketplace/fuel/fuel_request_api.dart' show FuelRequest;
import 'package:azaman/models/fuel_board.dart' show FuelState;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'package:azaman/work/work_ui.dart';

const _grades = {
  'PETROL': 'Petrol',
  'DIESEL': 'Diesel',
  'PREMIUM': 'Premium',
  'LPG': 'LPG',
};

extension on FuelRequest {
  String get code => '${reference.substring(0, 3)} ${reference.substring(3)}';
}

final fuelRequestsProvider = FutureProvider.autoDispose
    .family<List<FuelRequest>, String>((ref, business) async {
      // Two attendants can share a phone and employer but have different outlets.
      ref.watch(authProvider.select((auth) => auth.user?.id));
      final api = BusinessApi(ref.watch(apiClientProvider), business);
      var disposed = false;
      ref.onDispose(() => disposed = true);
      const path = '/business-os/fuel/requests';
      const invalid = FormatException(
        'The station requests could not be verified.',
      );
      final queue = <FuelRequest>[];
      final ids = <String>{};
      final cursors = <String>{};
      var next = path;
      // Publish a single verified queue, never a partial list if outlet
      // access changes while reading later pages. Bound malformed chains.
      while (!disposed) {
        final body = await api.read(next);
        final items = body['requests'];
        if (body['success'] != true || items is! List || items.length > 100) {
          throw invalid;
        }
        for (final item in items) {
          final request = FuelRequest.fromStation(readMap(item));
          if (request.businessProfileId != business ||
              !request.isPending ||
              !ids.add(request.id)) {
            throw invalid;
          }
          queue.add(request);
        }
        if (!body.containsKey('nextCursor')) return queue;
        final cursor = body['nextCursor'];
        if (cursor is! String ||
            cursor.length > 160 ||
            !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(cursor) ||
            !cursors.add(cursor) ||
            cursors.length >= 100) {
          throw invalid;
        }
        next = '$path?cursor=${Uri.encodeQueryComponent(cursor)}';
      }
      throw invalid;
    });

String _requestPath(FuelRequest item) =>
    '/business-os/fuel/stations/${inPath(item.locationId)}/requests/${inPath(item.id)}';

FuelRequest _verified(Json answer, FuelRequest item) {
  final saved = FuelRequest.fromStation(readMap(answer['request']));
  if (answer['success'] != true || !saved.matches(item) || !saved.isActive) {
    throw const FormatException('Acknowledgement not confirmed.');
  }
  return saved;
}

Future<FuelRequest> _acknowledge(
  BusinessApi api,
  FuelRequest item,
  bool Function() current,
) async {
  final path = _requestPath(item);
  try {
    final saved = _verified(await api.post('$path/acknowledge'), item);
    if (!saved.isPending) return saved;
  } catch (e) {
    // A refusal is final. For a lost or unreadable reply, only the
    // actor-scoped detail read can prove who acknowledged this request.
    if (e is ApiException &&
        e.statusCode >= 400 &&
        e.statusCode < 500 &&
        e.statusCode != 408) {
      rethrow;
    }
  }
  if (current()) {
    final recovered = _verified(await api.read(path), item);
    if (!recovered.isPending) return recovered;
  }
  throw const FormatException('Acknowledgement not confirmed.');
}

class FuelRequests extends ConsumerStatefulWidget {
  const FuelRequests({
    super.key,
    required StationsKey this.stationKey,
    required String this.businessName,
    required this.clock,
  }) : _boardId = null;

  /// The business page has its own refresh action and no employee record.
  const FuelRequests.forBoard({
    super.key,
    required String businessId,
    required this.clock,
  }) : _boardId = businessId,
       stationKey = null,
       businessName = null;

  final StationsKey? stationKey;
  final String? businessName;
  final String? _boardId;
  final DateTime Function() clock;

  @override
  ConsumerState<FuelRequests> createState() => _FuelRequestsState();
}

class _FuelRequestsState extends ConsumerState<FuelRequests>
    with WidgetsBindingObserver {
  String get _business => widget._boardId ?? widget.stationKey!.businessId;
  late final Timer _poll;
  bool _busy = false;
  bool _posting = false;
  bool _away = false;
  int _visit = 0;
  bool _awaitFresh = false;
  GlobalKey? _review;
  String? _problem;
  FuelRequest? _ack;
  // Pending requests remain visible so a driver can still cancel. A queue
  // refresh is not evidence that a grade has returned to stock.
  final _refused = <(String, String, String)>{};

  bool _soldOut(FuelRequest item) {
    if (_refused.contains((_business, item.locationId, item.grade))) {
      return true;
    }
    final board = ref.read(visibleFuelBoardProvider(_business)).asData?.value;
    final stop = board?.stops.where((s) => s.id == item.locationId).firstOrNull;
    final line = stop?.line(item.grade);
    final now = widget.clock();
    return line != null &&
        !line.saidAt.isAfter(now) &&
        line.stateAt(now) == FuelState.finished;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(const Duration(seconds: 12), (_) {
      if (!_away &&
          !_busy &&
          TickerMode.valuesOf(context).enabled &&
          ModalRoute.of(context)?.isCurrent != false) {
        _refresh();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed;
    if (_away == away) return;
    setState(() => _away = away);
    if (away) {
      _interrupt();
    } else {
      // A read started before the interruption might still be in flight.
      // Even then, only a fresh queue can grant the next review.
      ref.invalidate(fuelRequestsProvider(_business));
      ref.invalidate(fuelBoardProvider(_business));
    }
  }

  void _interrupt() {
    _visit++;
    _awaitFresh = true;
    _ack = null;
    _problem = null;
    final key = _review;
    _review = null;
    // A pending GET can be abandoned. A write may already have reached the
    // station, so keep review controls locked until that call returns.
    if (!_posting) _busy = false;
    if (key == null) return;
    // Dismiss only this queue's review, never another page above it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final button = key.currentContext;
      if (button == null) return;
      final sheet = ModalRoute.of(button);
      if (sheet is ModalBottomSheetRoute<bool> && sheet.isCurrent) {
        sheet.navigator?.pop(false);
      }
    });
  }

  void _refresh({bool manual = false}) {
    if ((manual || _refused.isNotEmpty) &&
        !ref.read(fuelBoardProvider(_business)).isLoading) {
      ref.invalidate(fuelBoardProvider(_business));
    }
    final provider = fuelRequestsProvider(_business);
    if (!ref.read(provider).isLoading) ref.invalidate(provider);
  }

  Future<void> _check(FuelRequest request) async {
    if (_busy || _away || _awaitFresh || _soldOut(request)) return;
    final business = _business;
    final visit = _visit;
    final client = ref.read(apiClientProvider);
    bool current() =>
        mounted &&
        !_away &&
        _visit == visit &&
        _business == business &&
        ref.read(apiClientProvider) == client;
    setState(() {
      _busy = true;
      _problem = null;
      _review = GlobalKey();
    });
    final ok = await AzamanConfirmSheet.show(
      context,
      title: 'Does this match the driver’s request?',
      message:
          '${request.station} · ${_grades[request.grade]}\n'
          '${request.code} · ${cedis(request.amountGhs)}\n\n'
          'Check the reference and amount with the driver. Not paid. Take payment separately at the station.',
      confirmLabel: 'Acknowledge request',
      confirmKey: const Key('fuel-ack-confirm'),
      cancelKey: _review,
    );
    if (!mounted || visit != _visit) return;
    _review = null;
    final provider = fuelRequestsProvider(business);
    var sent = false;
    try {
      if (ok != true || !current()) return;
      // A busy queue can change pages while we talk to the driver. Verify
      // this exact outlet and request without relying on list membership.
      final api = BusinessApi(client, business);
      final latest = await api.read(_requestPath(request));
      if (!current()) return;
      final checked = FuelRequest.fromStation(readMap(latest['request']));
      if (latest['success'] != true ||
          !checked.isActive ||
          !checked.matches(request) ||
          !request.expiresAt.isAfter(widget.clock())) {
        setState(
          () => _problem =
              'The request changed or expired. Check the list again.',
        );
        return;
      }
      if (!checked.isPending) {
        // The server only returns an acknowledged row to its own attendant.
        setState(() => _ack = checked);
        return;
      }
      if (_soldOut(request)) return;
      sent = _posting = true;
      final saved = await _acknowledge(api, request, current);
      if (current()) {
        setState(() => _ack = saved);
      }
    } catch (e) {
      if (current()) {
        if (e is ApiException &&
            e.statusCode == 409 &&
            e.code == 'GRADE_FINISHED') {
          setState(
            () => _refused.add((business, request.locationId, request.grade)),
          );
          ref.invalidate(fuelBoardProvider(business));
          return;
        }
        setState(
          () => _problem = e is ApiException && e.statusCode == 409
              ? plainError(e)
              : 'Acknowledgement not confirmed. Check the latest requests before trying again.',
        );
      }
    } finally {
      if (mounted && (visit == _visit || sent)) {
        setState(() {
          _busy = false;
          _posting = false;
        });
        if (ok == true) ref.invalidate(provider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_away) return const SizedBox.shrink();
    ref.listen(
      authProvider.select((auth) => auth.user?.id),
      (_, _) => _interrupt(),
    );
    final colors = ref.watch(themeProvider).colors;
    final provider = fuelRequestsProvider(_business);
    final list = ref.watch(provider);
    ref.listen(provider, (_, next) {
      if (next.asData != null && !next.isLoading) _awaitFresh = false;
    });
    ref.listen(visibleFuelBoardProvider(_business), (_, next) {
      final board = next.asData?.value;
      if (next.isLoading || board == null || _refused.isEmpty) return;
      final now = widget.clock();
      setState(() {
        _refused.removeWhere((key) {
          if (key.$1 != _business) return false;
          final stop = board.stops.where((s) => s.id == key.$2).firstOrNull;
          final line = stop?.line(key.$3);
          return line != null &&
              !line.saidAt.isAfter(now) &&
              line.stateAt(now) == FuelState.available;
        });
      });
    });
    final stops = ref
        .watch(visibleFuelBoardProvider(_business))
        .asData
        ?.value
        .stops;
    final single = widget.stationKey != null && stops?.length == 1
        ? stops!.single
        : null;
    if (widget.stationKey case final key?) {
      ref.listen(stationsProvider(key), (before, next) {
        if (next.isLoading && !_busy) _refresh();
      });
    }
    final heading = TextStyle(
      color: colors.textPrimary,
      fontSize: 20,
      fontWeight: FontWeight.w800,
    );
    final detail = TextStyle(
      color: colors.textSecondary,
      fontSize: 14,
      height: 1.4,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Station requests', style: heading),
                ),
              ),
              IconButton(
                key: const Key('fuel-requests-refresh'),
                tooltip: 'Refresh fuel requests',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: list.isLoading || _busy
                    ? null
                    : () => _refresh(manual: true),
                icon: Icon(
                  HugeIconsStroke.refresh,
                  color: colors.textSecondary,
                  size: 22,
                ),
              ),
            ],
          ),
          if (widget.businessName case final name?)
            Text(
              'WORK · ${name.toUpperCase()}',
              style: detail.copyWith(fontSize: 12),
            ),
          if (single != null) Text(single.label, style: heading),
          const SizedBox(height: 14),
          if (_problem != null)
            WorkNote(
              kind: WorkNoteKind.warning,
              icon: HugeIconsStroke.alert02,
              text: _problem!,
            ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.isDark
                  ? const Color(0xFF14362C)
                  : const Color(0xFFB8EBD6),
              borderRadius: BorderRadius.circular(28),
            ),
            child: list.when(
              skipLoadingOnRefresh: !_awaitFresh,
              loading: () => const AzLoadingRows(rows: 1),
              error: (e, _) => WorkNote(
                kind: WorkNoteKind.warning,
                icon: HugeIconsStroke.alert02,
                text: plainError(
                  e,
                  fallback:
                      'Could not load fuel requests. Refresh to check again.',
                ),
              ),
              data: (items) => WorkTicker(
                builder: (_, _) {
                  final now = widget.clock();
                  final pending = items
                      .where((r) => r.expiresAt.isAfter(now))
                      .toList();
                  final ack = _ack;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (pending.isEmpty) ...[
                        Text(
                          'Ready for requests',
                          textAlign: TextAlign.center,
                          style: heading,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Requests for your station will appear here.',
                          textAlign: TextAlign.center,
                          style: detail,
                        ),
                        const SizedBox(height: 16),
                      ],
                      for (final request in pending) ...[
                        _card(
                          request,
                          colors,
                          detail,
                          single?.id != request.locationId ||
                              single?.label != request.station,
                          list.isLoading,
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (ack != null &&
                          ack.expiresAt.isAfter(now) &&
                          stops?.any((s) => s.id == ack.locationId) ==
                              true) ...[
                        WorkNote(
                          key: const Key('fuel-last-ack'),
                          kind: WorkNoteKind.confirmed,
                          icon: HugeIconsStroke.checkmarkCircle02,
                          text:
                              '${ack.code} acknowledged at ${workClock(ack.acknowledgedAt!)}. Not paid.\n'
                              '${ack.station} · ${_grades[ack.grade]} · ${cedis(ack.amountGhs)}',
                        ),
                        const SizedBox(height: 12),
                      ],
                      Text(
                        'Take payment and fill the vehicle at the station.',
                        textAlign: TextAlign.center,
                        style: detail,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(
    FuelRequest request,
    AzamanColors colors,
    TextStyle detail,
    bool showStation,
    bool refreshing,
  ) {
    final strong = TextStyle(
      color: colors.textPrimary,
      fontWeight: FontWeight.w700,
      fontSize: 17,
    );
    return Container(
      key: ValueKey('fuel-request-${request.id}'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(21),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showStation) Text(request.station, style: detail),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              Text(_grades[request.grade]!, style: strong),
              Text('Not paid', style: detail),
            ],
          ),
          const SizedBox(height: 12),
          FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text(
              cedis(request.amountGhs),
              style: strong.copyWith(fontSize: 36, letterSpacing: -1),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text(
              request.code,
              style: strong.copyWith(fontSize: 32, letterSpacing: 4),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _soldOut(request)
                ? 'Sold out at this station. Check with the driver. Refresh after stock returns.'
                : 'Match the code and amount with the driver before acknowledging.',
            style: detail,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: ValueKey('fuel-check-${request.id}'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 52),
              backgroundColor: const Color(0xFF11241F),
              foregroundColor: Colors.white,
              side: colors.isDark
                  ? const BorderSide(color: Color(0xFFB8EBD6))
                  : null,
            ),
            onPressed: _busy || refreshing || _soldOut(request)
                ? null
                : () => _check(request),
            child: const Text(
              'Acknowledge request',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
