import 'dart:async';
import 'dart:convert';

import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/work/handover_review.dart';
import 'package:azaman/work/eat/service_place.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef HandoffPeer = ({int id, String name});
typedef TableOffer = ({
  String id,
  String tabId,
  bool incoming,
  HandoffPeer peer,
  DateTime expires,
});
typedef TableTransfers = ({
  List<TableOffer> offers,
  Map<String, ({int waiter, String? reason})> review,
  Map<String, List<HandoffPeer>> eligible,
});

/// Deliberately separate from manager reassignment. A pending request never
/// gives away a table. Only the refreshed floor can change its owner.
class FloorHandoverService {
  FloorHandoverService(this._api, String business)
    : _headers = workplaceHeaders(business)!;
  final ApiClient _api;
  final Map<String, String> _headers;
  static const _path = '/dine-in/floor/handovers';
  DateTime? _retryAt;

  HandoffPeer _peer(Map row) {
    final id = row['id'];
    if (id is! int || id <= 0) throw const FormatException();
    final name = (row['username'] as String?)?.trim();
    return (id: id, name: name == null || name.isEmpty ? '—' : name);
  }

  String _id(dynamic value) {
    if (value is! String ||
        value.trim().isEmpty ||
        value == '.' ||
        value == '..') {
      throw const FormatException();
    }
    return value;
  }

  Future<TableTransfers?> read() async {
    if (_retryAt?.isAfter(DateTime.now()) == true) return null;
    try {
      final res = await _api.get(_path, headers: _headers);
      if (res.statusCode != 200) {
        throw ApiException(message: 'Unavailable', statusCode: res.statusCode);
      }
      final body = jsonDecode(res.body) as Map;
      if (body['success'] != true) throw const FormatException();
      final offers = <TableOffer>[];
      for (final row in (body['offers'] as List).cast<Map>()) {
        final incoming = switch (row['direction']) {
          'IN' => true,
          'OUT' => false,
          _ => throw const FormatException(),
        };
        final expires = DateTime.parse(row['expiresAt'] as String);
        if (expires.isAfter(DateTime.now())) {
          offers.add((
            id: _id(row['id']),
            tabId: _id(row['tabId']),
            incoming: incoming,
            peer: _peer(row['peer'] as Map),
            expires: expires,
          ));
        }
      }
      offers.sort((a, b) {
        final byTime = a.expires.compareTo(b.expires);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
      return (
        offers: offers,
        review: {
          for (final row in ((body['review'] as List?) ?? const []).cast<Map>())
            if (row['waiterUserId'] is int && (row['waiterUserId'] as int) > 0)
              _id(row['tabId']): (
                waiter: row['waiterUserId'] as int,
                reason: row['reason'] is String
                    ? row['reason'] as String
                    : null,
              ),
        },
        eligible: {
          for (final row in (body['eligible'] as List).cast<Map>())
            _id(row['tabId']): (row['peers'] as List)
                .cast<Map>()
                .map(_peer)
                .toList(),
        },
      );
    } on ApiException catch (e) {
      if (e.statusCode != 404 && e.statusCode != 503) rethrow;
      _retryAt = DateTime.now().add(
        Duration(seconds: e.statusCode == 404 ? 300 : 30),
      );
      return null;
    }
  }

  Future<void> request(String tabId, int toUserId) =>
      _write(null, {'tabId': _id(tabId), 'toUserId': toUserId}, 'PENDING');

  Future<void> decide(TableOffer offer, String decision) {
    if (!offer.expires.isAfter(DateTime.now())) {
      throw StateError('Expired offer');
    }
    final expected = switch ((offer.incoming, decision)) {
      (true, 'ACCEPT') => 'ACCEPTED',
      (true, 'DECLINE') => 'DECLINED',
      (false, 'CANCEL') => 'CANCELLED',
      _ => throw StateError('Invalid handover decision'),
    };
    return _write(offer.id, {'decision': decision}, expected);
  }

  Future<void> _write(
    String? id,
    Map<String, dynamic> body,
    String expected,
  ) async {
    final path = id == null ? _path : '$_path/${Uri.encodeComponent(_id(id))}';
    final response = await _api.post(path, body, headers: _headers);
    final data = jsonDecode(response.body) as Map;
    final returned = _id(data['id']);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        data['success'] != true ||
        data['status'] != expected ||
        (id != null && id != returned)) {
      throw const FormatException('Unconfirmed handover');
    }
  }
}

// The floor notifier changes with account, workplace or branch. Its lifetime
// also bounds the compatibility cooldown for older servers.
final _service = Provider.autoDispose<FloorHandoverService?>((ref) {
  ref.watch(floorControllerProvider.notifier);
  final id = ref.watch(serviceBusinessProvider);
  if (id == null || id.isEmpty) return null;
  return FloorHandoverService(ref.watch(apiClientProvider), id);
});

final _requests = FutureProvider.autoDispose<TableTransfers?>((ref) async {
  final service = ref.watch(_service);
  final floor = ref.watch(floorControllerProvider).asData?.value;
  if (service == null || floor == null) return null;
  // The floor may stay open without any socket activity. Retire an offer
  // at its own deadline rather than waiting for the next floor refresh.
  Timer? expiry;
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    expiry?.cancel();
  });
  final data = await service.read();
  if (!disposed && data != null && data.offers.isNotEmpty) {
    final first = data.offers
        .map((offer) => offer.expires)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    expiry = Timer(first.difference(DateTime.now()), ref.invalidateSelf);
  }
  return data;
});

class FloorHandovers extends ConsumerWidget {
  const FloorHandovers({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(_service);
    if (service == null) return const SizedBox.shrink();
    return _HandoverActions(key: ObjectKey(service), service: service);
  }
}

class _HandoverActions extends ConsumerStatefulWidget {
  const _HandoverActions({super.key, required this.service});
  final FloorHandoverService service;
  @override
  ConsumerState<_HandoverActions> createState() => _HandoverState();
}

class _HandoverState extends ConsumerState<_HandoverActions> {
  bool busy = false;
  String? notice;
  bool choosing = false;

  bool get active => mounted && identical(widget.service, ref.read(_service));

  Future<void> _send(
    TableTransfers reviewed,
    Future<void> Function() send,
    String confirmed,
  ) async {
    if (!active || busy) return;
    final latest = ref.read(_requests);
    if (latest.isLoading || latest.asData?.value != reviewed) return;
    final floor = ref.read(floorControllerProvider.notifier);
    setState(() {
      busy = true;
      notice = null;
    });
    var message =
        'Handover not confirmed. Check the floor before trying again.';
    try {
      await send();
      message = confirmed;
    } catch (_) {
      // A lost response can still mean the change was saved.
    } finally {
      if (active) {
        setState(() {
          choosing = false;
          notice = message;
        });
        ref.invalidate(_requests);
        await floor.refresh();
        if (active) setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(_requests);
    final data = snapshot.isLoading ? null : snapshot.asData?.value;
    final floor = ref.watch(floorControllerProvider).asData?.value;
    if (floor == null) return const SizedBox.shrink();
    final offers = [
      for (final row in data?.offers ?? const <TableOffer>[])
        if (row.expires.isAfter(DateTime.now()) &&
            const {
              'OPEN',
              'FINALIZED',
            }.contains(floor.byTab(row.tabId)?.status) &&
            floor.byTab(row.tabId)?.mine == !row.incoming)
          row,
    ];
    final mine = [
      for (final t in floor.mine)
        if (const {'OPEN', 'FINALIZED'}.contains(t.status) &&
            !offers.any((o) => o.tabId == t.tabId) &&
            data?.eligible[t.tabId]?.any((p) => p.id != floor.myUserId) == true)
          t,
    ];
    final review = [
      if (floor.canAssign && data != null)
        for (final row in data.review.entries)
          if (floor.byTab(row.key) case final t?)
            if (t.waiter?.id == row.value.waiter &&
                const {'OPEN', 'FINALIZED'}.contains(t.status))
              handoverReviewLabel(t.title, row.value.reason),
    ];
    if (offers.isEmpty &&
        mine.isEmpty &&
        review.isEmpty &&
        notice == null &&
        !busy) {
      return const SizedBox.shrink();
    }
    Widget button(String label, VoidCallback tap, String key) => TextButton(
      key: ValueKey(key),
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: busy ? null : tap,
      child: Text(label),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (busy) const LinearProgressIndicator(),
        if (review.isNotEmpty)
          Text(
            'Check table cover for ${review.join(', ')}. Open the table to review its waiter.',
          ),

        if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
        if (data != null) ...[
          for (final offer in offers) ...[
            Text(
              offer.incoming
                  ? '${offer.peer.name} offered you ${floor.byTab(offer.tabId)!.title}'
                  : '${floor.byTab(offer.tabId)!.title} stays with you until ${offer.peer.name} accepts.',
            ),
            Text(
              handoverDeadline(offer.expires),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (floor.byTab(offer.tabId)!.isFinalized)
              const Text('Bill finalized. Payment may still be due.'),
            Wrap(
              children: [
                if (offer.incoming) ...[
                  button(
                    'Accept',
                    () => _send(
                      data,
                      () => widget.service.decide(offer, 'ACCEPT'),
                      'Handover accepted.',
                    ),
                    'floor-accept-${offer.id}',
                  ),
                  button(
                    'Decline',
                    () => _send(
                      data,
                      () => widget.service.decide(offer, 'DECLINE'),
                      'Handover declined.',
                    ),
                    'floor-decline-${offer.id}',
                  ),
                ] else
                  button(
                    'Cancel request',
                    () => _send(
                      data,
                      () => widget.service.decide(offer, 'CANCEL'),
                      'Request cancelled.',
                    ),
                    'floor-cancel-${offer.id}',
                  ),
              ],
            ),
          ],
          if (mine.isNotEmpty) ...[
            button(
              choosing ? 'Close handover' : 'Offer a table',
              () => setState(() {
                choosing = !choosing;
                notice = null;
              }),
              'floor-offer',
            ),
            if (choosing) ...[
              const Text('You keep the table until your teammate accepts.'),
              for (final t in mine)
                Wrap(
                  children: [
                    for (final peer in data.eligible[t.tabId]!)
                      if (peer.id != floor.myUserId)
                        button(
                          'Offer ${t.title} to ${peer.name}',
                          () => _send(
                            data,
                            () => widget.service.request(t.tabId, peer.id),
                            'Handover request sent.',
                          ),
                          'floor-offer-${t.tabId}-${peer.id}',
                        ),
                  ],
                ),
            ],
          ],
        ],
      ],
    );
  }
}
