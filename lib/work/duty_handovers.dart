import 'dart:async';
import 'dart:convert';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/work/handover_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

typedef _Peer = ({int id, String name});
typedef _Offer = ({
  String id,
  String job,
  String label,
  bool incoming,
  _Peer peer,
  DateTime expiry,
});
typedef _Job = ({String id, String label, List<_Peer> peers});
typedef _Snapshot = ({
  List<_Offer> offers,
  List<_Job> eligible,
  List<String> review,
});

String _id(Object? value) {
  if (value is! String ||
      value.trim().isEmpty ||
      value == '.' ||
      value == '..') {
    throw const FormatException('Missing duty reference.');
  }
  return value;
}

String _label(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : '—';

_Peer _peer(Map row) {
  final id = row['id'];
  if (id is! int || id <= 0) {
    throw const FormatException();
  }
  return (id: id, name: _label(row['username']));
}

class _Service {
  _Service(this.api, this.kind, this.headers, this.jobId);
  final String? jobId;
  final ApiClient api;
  final String kind;
  final Map<String, String> headers;
  static const path = '/business-os/duty-handovers';

  Future<_Snapshot> load(String account) async {
    final response = await api.get('$path?kind=$kind', headers: headers);
    if (response.statusCode != 200) {
      throw ApiException(
        message: 'Handover unavailable',
        statusCode: response.statusCode,
      );
    }
    final data = jsonDecode(response.body) as Map;
    if (data['success'] != true) {
      throw const FormatException();
    }
    final offers = <_Offer>[];
    for (final row in (data['offers'] as List).cast<Map>()) {
      if (jobId != null && row['jobId'] != jobId) continue;
      final expiry = DateTime.parse(row['expiresAt'] as String);
      if (!expiry.isAfter(DateTime.now())) continue;
      final incoming = switch (row['direction']) {
        'IN' => true,
        'OUT' => false,
        _ => throw const FormatException(),
      };
      offers.add((
        id: _id(row['id']),
        job: _id(row['jobId']),
        label: _label(row['label']),
        incoming: incoming,
        peer: _peer(row['peer'] as Map),
        expiry: expiry,
      ));
    }
    final jobs = <_Job>[];
    for (final row in (data['eligible'] as List).cast<Map>()) {
      final id = _id(row['jobId']);
      if (jobId != null && id != jobId) continue;
      if (offers.any((o) => o.job == id)) continue;
      final peers = (row['peers'] as List)
          .cast<Map>()
          .map(_peer)
          .where((p) => p.id.toString() != account)
          .toList();
      if (peers.isNotEmpty) {
        jobs.add((id: id, label: _label(row['label']), peers: peers));
      }
    }
    offers.sort((a, b) {
      final byTime = a.expiry.compareTo(b.expiry);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
    return (
      offers: offers,
      eligible: jobs,
      review: [
        for (final row in (data['review'] as List).cast<Map>())
          if (jobId == null || row['jobId'] == jobId)
            handoverReviewLabel(_label(row['label']), row['reason']),
      ],
    );
  }

  Future<void> offer(_Job job, _Peer peer) =>
      _post(null, {'jobId': job.id, 'toUserId': peer.id}, 'PENDING');

  Future<void> decide(_Offer offer, String decision) {
    if (!offer.expiry.isAfter(DateTime.now())) {
      throw StateError('Expired offer');
    }
    final expected = switch ((offer.incoming, decision)) {
      (true, 'ACCEPT') => 'ACCEPTED',
      (true, 'DECLINE') => 'DECLINED',
      (false, 'CANCEL') => 'CANCELLED',
      _ => throw StateError('Wrong decision for this offer'),
    };
    return _post(offer.id, {'decision': decision}, expected);
  }

  Future<void> _post(
    String? id,
    Map<String, dynamic> body,
    String status,
  ) async {
    final res = await api.post(
      id == null ? path : '$path/${Uri.encodeComponent(id)}',
      {'kind': kind, ...body},
      headers: headers,
    );
    final data = jsonDecode(res.body) as Map;
    final received = _id(data['id']);
    if (res.statusCode < 200 ||
        res.statusCode >= 300 ||
        data['success'] != true ||
        data['status'] != status ||
        (id != null && id != received)) {
      throw const FormatException('Handover not confirmed.');
    }
  }
}

/// Only the server names eligible peers and assignments needing review.
/// Each business, signed-in worker and kind owns a separate view lifetime.
class DutyHandovers extends ConsumerWidget {
  const DutyHandovers({
    super.key,
    required this.businessId,
    this.jobId,
    required this.kind,
    required this.onChanged,
  });
  final String businessId;
  final String? jobId;
  final String kind;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider.select((a) => a.user?.id));
    if (user == null ||
        user.isEmpty ||
        !const {'ROOM', 'STOCK'}.contains(kind)) {
      return const SizedBox.shrink();
    }
    final api = ref.watch(apiClientProvider);
    try {
      final service = _Service(api, kind, workplaceHeaders(businessId)!, jobId);
      return _Actions(
        key: ValueKey((user, businessId, kind, api, jobId)),
        account: user,
        service: service,
        onChanged: onChanged,
      );
    } on FormatException {
      return const SizedBox.shrink();
    }
  }
}

class _Actions extends ConsumerStatefulWidget {
  const _Actions({
    super.key,
    required this.account,
    required this.service,
    required this.onChanged,
  });
  final String account;
  final _Service service;
  final VoidCallback onChanged;
  @override
  ConsumerState<_Actions> createState() => _ActionsState();
}

class _ActionsState extends ConsumerState<_Actions>
    with WidgetsBindingObserver {
  int _revision = 0;
  bool _saving = false;
  bool _failed = false;
  bool _loading = false;
  bool _choosing = false;
  bool _foreground = true;
  String? _notice;
  _Snapshot? _data;
  Timer? _expiry;
  Timer? _debounce;
  late final StreamSubscription<({String business, String kind})> _updates;
  late final StreamSubscription<void> _connections;
  bool _pending = false;

  void _invalidate() {
    if (!_active) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 160), () {
      if (!_active || _saving) return;
      if (_loading) {
        _pending = true;
        return;
      }
      setState(() {
        _data = null;
        _notice = null;
        _choosing = false;
      });
      widget.onChanged();
      unawaited(_load());
    });
  }

  bool get _active =>
      mounted &&
      _foreground &&
      ref.read(authProvider).user?.id == widget.account &&
      identical(ref.read(apiClientProvider), widget.service.api);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updates = SocketService.instance.dutyUpdates.listen((update) {
      if (update.business == widget.service.headers['x-azaman-business'] &&
          update.kind == widget.service.kind) {
        _invalidate();
      }
    });
    _connections = SocketService.instance.connections.listen(
      (_) => _invalidate(),
    );
    _load();
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _debounce?.cancel();
    unawaited(_updates.cancel());
    unawaited(_connections.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _expiry?.cancel();
      _revision++;
      setState(() {
        _data = null;
        _notice = null;
        _choosing = false;
        _loading = false;
        _failed = false;
      });
    } else if (!_saving) {
      _load();
    }
  }

  Future<void> _load() async {
    if (!_active || _saving || _loading) return;
    final revision = ++_revision;
    _expiry?.cancel();
    setState(() {
      _loading = true;
      _failed = false;
    });
    _Snapshot? next;
    var failed = false;
    try {
      next = await widget.service.load(widget.account);
    } catch (e) {
      failed =
          e is! ApiException ||
          !const {401, 403, 404, 410, 503}.contains(e.statusCode);
    }
    if (!_active || revision != _revision) return;
    setState(() {
      _data = next;
      _failed = failed;
      _loading = false;
      if (next == null && !failed) _notice = null;
    });
    if (_pending) {
      _pending = false;
      _invalidate();
    }
    if (next != null && next.offers.isNotEmpty) {
      final at = next.offers
          .map((offer) => offer.expiry)
          .reduce((a, b) => a.isBefore(b) ? a : b);
      _expiry = Timer(at.difference(DateTime.now()), _load);
    }
  }

  Future<void> _send(
    _Snapshot reviewed,
    Future<void> Function() action,
    String success,
  ) async {
    if (!_active || _saving || _loading || _data != reviewed) return;
    final revision = ++_revision;
    _expiry?.cancel();
    setState(() {
      _saving = true;
      _notice = null;
    });
    var confirmed = false;
    try {
      await action();
      confirmed = true;
    } catch (_) {
      // The response may have been lost. Refresh before allowing another tap.
    }
    if (!mounted) return;
    _saving = false;
    if (!_active) return;
    if (revision == _revision) {
      setState(() {
        _choosing = false;
        _data = null;
        _notice = confirmed
            ? success
            : 'Handover not confirmed. Check the assignment before trying again.';
      });
    }
    widget.onChanged();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final busy = _saving || _loading;
    if (data == null && !_failed && _notice == null && !_saving) {
      return const SizedBox.shrink();
    }
    Widget button(String label, VoidCallback tap) => TextButton(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: busy ? null : tap,
      child: Text(label),
    );
    final noun = widget.service.kind == 'ROOM' ? 'room task' : 'stock count';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (data != null && data.eligible.isNotEmpty)
              button(
                _choosing ? 'Close handover' : 'Offer a $noun',
                () => setState(() {
                  _choosing = !_choosing;
                  _notice = null;
                }),
              )
            else
              Text(_failed ? 'Could not check handovers.' : 'Handovers'),
            IconButton(
              tooltip: 'Refresh handovers',
              onPressed: busy ? null : _load,
              icon: const Icon(HugeIconsStroke.refresh),
            ),
          ],
        ),
        if (_notice != null) Semantics(liveRegion: true, child: Text(_notice!)),
        if (data != null) ...[
          if (data.review.isNotEmpty)
            Text('Review cover for ${data.review.join(', ')}.'),
          for (final offer in data.offers) ...[
            Text(
              offer.incoming
                  ? '${offer.peer.name} offered you ${offer.label}'
                  : '${offer.label} stays with you until ${offer.peer.name} accepts.',
            ),
            Text(
              handoverDeadline(offer.expiry),
              style: Theme.of(context).textTheme.bodySmall,
            ),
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
                  ),
                  button(
                    'Decline',
                    () => _send(
                      data,
                      () => widget.service.decide(offer, 'DECLINE'),
                      'Handover declined.',
                    ),
                  ),
                ] else
                  button(
                    'Cancel request',
                    () => _send(
                      data,
                      () => widget.service.decide(offer, 'CANCEL'),
                      'Request cancelled.',
                    ),
                  ),
              ],
            ),
          ],
          if (_choosing && data.eligible.isNotEmpty) ...[
            const Text('You keep the assignment until your teammate accepts.'),
            for (final job in data.eligible)
              Wrap(
                children: [
                  for (final peer in job.peers)
                    button(
                      'Offer ${job.label} to ${peer.name}',
                      () => _send(
                        data,
                        () => widget.service.offer(job, peer),
                        'Handover request sent.',
                      ),
                    ),
                ],
              ),
          ],
        ],
      ],
    );
  }
}
