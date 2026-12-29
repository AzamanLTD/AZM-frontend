import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/marketplace/fuel/fuel_request_api.dart' show FuelRequest;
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
      final api = BusinessApi(ref.watch(apiClientProvider), business);
      final body = await api.read('/business-os/fuel/requests');
      final items = body['requests'];
      if (body['success'] != true || items is! List) {
        throw const FormatException('The station requests did not load.');
      }
      final ids = <String>{};
      return items.map((item) {
        final request = FuelRequest.fromStation(readMap(item));
        if (request.businessProfileId != business ||
            !request.isPending ||
            !ids.add(request.id)) {
          throw const FormatException(
            'The station requests could not be verified.',
          );
        }
        return request;
      }).toList();
    });

Future<FuelRequest> _acknowledge(BusinessApi api, FuelRequest item) async {
  final answer = await api.post(
    '/business-os/fuel/stations/${inPath(item.locationId)}/requests/${inPath(item.id)}/acknowledge',
  );
  final saved = FuelRequest.fromStation(readMap(answer['request']));
  if (answer['success'] != true ||
      saved.status != 'ACKNOWLEDGED' ||
      !saved.matches(item)) {
    throw const FormatException('Acknowledgement not confirmed.');
  }
  return saved;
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
  bool _away = false;
  String? _problem;
  FuelRequest? _ack;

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
    setState(() => _away = state != AppLifecycleState.resumed);
    if (!_away) _refresh();
  }

  void _refresh() {
    final provider = fuelRequestsProvider(_business);
    if (!ref.read(provider).isLoading) ref.invalidate(provider);
  }

  Future<void> _check(FuelRequest request) async {
    if (_busy || _away) return;
    final business = _business;
    setState(() {
      _busy = true;
      _problem = null;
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
    );
    if (!mounted) return;
    final provider = fuelRequestsProvider(business);
    try {
      if (ok != true || _away || _business != business) return;
      // Check the outlet-scoped queue again in case access or the request
      // changed while the attendant was talking to the driver.
      final latest = await ref.refresh(provider.future);
      if (!mounted || _away || _business != business) return;
      if (!latest.any(request.matches) ||
          !request.expiresAt.isAfter(widget.clock())) {
        setState(
          () => _problem =
              'The request changed or expired. Check the list again.',
        );
        return;
      }
      final saved = await _acknowledge(
        BusinessApi(ref.read(apiClientProvider), business),
        request,
      );
      if (mounted && business == _business) {
        setState(() => _ack = saved);
      }
    } catch (e) {
      if (mounted && business == _business) {
        setState(
          () => _problem = e is ApiException && e.statusCode == 409
              ? plainError(e)
              : 'Acknowledgement not confirmed. Check the latest requests before trying again.',
        );
      }
    } finally {
      if (mounted && business == _business) {
        setState(() => _busy = false);
        if (ok == true) ref.invalidate(provider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_away) return const SizedBox.shrink();
    final colors = ref.watch(themeProvider).colors;
    final list = ref.watch(fuelRequestsProvider(_business));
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
                onPressed: list.isLoading || _busy ? null : _refresh,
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
              skipLoadingOnRefresh: true,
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
            'Match the code and amount with the driver before acknowledging.',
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
            onPressed: _busy || refreshing ? null : () => _check(request),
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
