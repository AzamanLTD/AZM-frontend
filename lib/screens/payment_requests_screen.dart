import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:azaman/widgets/az_message.dart';

import 'package:azaman/utils/az_money.dart';

// Only a positively identified cedi amount can be shown or added. Keep the
// exact digits from the request through the list, total and detail sheet.
BigInt? _pesewas(Map<String, dynamic> request) {
  if (request['currency']?.toString().toUpperCase() != 'GHS') return null;
  final raw = request['amount']?.toString().trim() ?? '';
  if (!RegExp(r'^\d{1,30}(?:\.\d{1,2})?$').hasMatch(raw)) return null;
  final parts = raw.split('.');
  final fraction = parts.length == 1 ? '00' : parts.last.padRight(2, '0');
  final value = BigInt.parse(parts.first + fraction);
  return value > BigInt.zero ? value : null;
}

String _cedis(BigInt? value) {
  if (value == null) return '—';
  final digits = value.toString().padLeft(3, '0');
  final split = digits.length - 2;
  final decimal = '${digits.substring(0, split)}.${digits.substring(split)}';
  return AzMoney.ghsExact(decimal)!.replaceFirst(AzMoney.nbsp, ' ');
}

enum _RequestDirection { incoming, outgoing }

/// First-class requests inbox/outbox. It is independent of chat and uses only
/// the standalone /payment-requests API contract (AZM-backend PR #332):
///
///   • GET  /payment-requests?direction=INCOMING|OUTGOING — list rows carry
///     NO token material and NO share URL (the server only issues a LINK's
///     shareUrl inside the create response).
///   • POST /payment-requests/:id/cancel — requester-only, idempotent,
///     single-winner on PENDING.
///   • POST /payment-requests/:id/decline — recipient-only, DIRECT only,
///     idempotent, single-winner on PENDING.
///
/// There is NO pay/accept-and-pay endpoint and NO PAID status: the backend
/// has no GHS settlement rail yet (a separate, tracked dependency). This
/// screen therefore never renders a paid state or a payment action. Tapping
/// a row opens a detail sheet built ONLY from the list DTO — no token is
/// invented and no share URL is reconstructed.
class PaymentRequestsScreen extends ConsumerStatefulWidget {
  const PaymentRequestsScreen({super.key});

  @override
  ConsumerState<PaymentRequestsScreen> createState() =>
      _PaymentRequestsScreenState();
}

class _PaymentRequestsScreenState extends ConsumerState<PaymentRequestsScreen> {
  _RequestDirection _direction = _RequestDirection.incoming;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _requests = const [];

  /// Per-request retry handles for the idempotent terminal operations. The
  /// r42 client operation-instance model: a retry of the SAME cancel/decline
  /// must reuse the SAME durable instance (and therefore the same
  /// Idempotency-Key); acting on a different request starts a new instance.
  final Map<String, FinancialOperationRef> _operations = {};

  static const _terminalStatuses = {'CANCELLED', 'DECLINED', 'EXPIRED'};

  FinancialOperationRef _operationRef(String requestId, String action) =>
      _operations.putIfAbsent('$action:$requestId', FinancialOperationRef.new);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  int _loadVersion = 0;

  String? _nextCursor;
  bool _loadingMore = false;
  bool _pageFailed = false;
  final Set<String> _seenCursors = {};

  Future<void> _load({bool older = false}) async {
    final cursor = older ? _nextCursor : null;
    if (older && (cursor == null || _loadingMore || _loading)) return;
    final version = ++_loadVersion;
    setState(() {
      _loading = !older;
      _loadingMore = older;
      _pageFailed = false;
      if (!older) {
        _seenCursors.clear();
        _nextCursor = null;
      }
      _error = null;
    });
    try {
      final direction = _direction == _RequestDirection.incoming
          ? 'INCOMING'
          : 'OUTGOING';
      final response = await ref
          .read(apiClientProvider)
          .get(
            '/payment-requests?direction=$direction'
            '${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}',
          );
      // A late incoming page must never acquire the outgoing Cancel action.
      if (!mounted || version != _loadVersion) return;
      final decoded = jsonDecode(response.body);
      final root = decoded is Map<String, dynamic>
          ? decoded
          : <String, dynamic>{};
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          message: (root['message'] ?? 'Could not load payment requests.')
              .toString(),
          statusCode: response.statusCode,
          code: root['code']?.toString(),
        );
      }
      final data = root['data'] is Map<String, dynamic>
          ? root['data'] as Map<String, dynamic>
          : root;
      final raw = data['requests'];
      if (root['success'] == false || raw is! List) {
        throw const FormatException('Missing payment requests');
      }
      final requests = List<Map<String, dynamic>>.from(raw);
      final next = data['nextCursor'];
      if ((next != null &&
              (next is! String ||
                  next.trim().isEmpty ||
                  requests.isEmpty ||
                  _seenCursors.contains(next))) ||
          (data['hasMore'] == true && next == null)) {
        throw const FormatException('Invalid request cursor');
      }
      final combined = [if (older) ..._requests, ...requests];
      final ids = <String>{};
      for (final row in combined) {
        final id = row['id']?.toString().trim();
        if (id == null || id.isEmpty || !ids.add(id)) {
          throw const FormatException('Unidentified or repeated request');
        }
      }
      setState(() {
        if (next is String) _seenCursors.add(next);
        _nextCursor = next as String?;
        _loadingMore = false;
        _requests = combined;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || version != _loadVersion) return;
      setState(() {
        if (older) {
          _loadingMore = false;
          _pageFailed = true;
          return;
        }
        _error = error is ApiException
            ? error.message
            : 'Payment requests are unavailable. Please try again.';
        _loading = false;
      });
    }
  }

  Future<void> _selectDirection(_RequestDirection direction) async {
    if (_direction == direction) return;
    AzamanHaptics.toggle();
    setState(() {
      _direction = direction;
      _requests = const [];
    });
    await _load();
  }

  String _person(Map<String, dynamic> request) {
    final person = _direction == _RequestDirection.incoming
        ? request['requester']
        : request['recipient'];
    if (person is Map) {
      final value =
          person['displayName'] ??
          person['name'] ??
          person['username'] ??
          person['azamanId'];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }
    final value = _direction == _RequestDirection.incoming
        ? request['requesterDisplayName']
        : request['recipientDisplayName'];
    return value?.toString().trim().isNotEmpty == true
        ? value.toString()
        : _direction == _RequestDirection.incoming
        ? 'Azaman contact'
        : 'Anyone with the link';
  }

  bool get _viewerIsRequester => _direction == _RequestDirection.outgoing;

  /// Idempotent terminal transition (cancel for the requester, decline for
  /// the recipient of a DIRECT request). Operation identity is the durable
  /// client instance: a retry of the same action reuses the same key, so a
  /// 409/timeout never double-fires.
  Future<String?> _resolve({
    required Map<String, dynamic> request,
    required String action,
    required void Function(String message) onMessage,
  }) async {
    final requestId = request['id']?.toString() ?? '';
    if (requestId.isEmpty) {
      onMessage('This request has no server identity. Refresh and try again.');
      return null;
    }
    final ref = _operationRef(requestId, action);
    final outcome = await _resolveRequest(
      action: action,
      id: requestId,
      opRef: ref,
    );
    if (outcome == null) return null;
    final updated = outcome;
    if (!mounted) return null;
    final statusCode = updated['statusCode'] as int;
    final root = updated['body'] is Map<String, dynamic>
        ? updated['body'] as Map<String, dynamic>
        : <String, dynamic>{};
    final message = (root['message'] ?? 'The request could not be updated.')
        .toString();
    if (statusCode < 200 || statusCode >= 300) {
      // Unknown outcomes (5xx, network, 401, 429) keep the operation ref
      // armed: the SAME retry reuses the SAME idempotency key, so it can
      // never double-fire. Definitive 4xx conflicts converge honestly on
      // the server-reported committed state.
      final unknown =
          statusCode == 0 ||
          statusCode >= 500 ||
          statusCode == 401 ||
          statusCode == 429;
      onMessage(
        unknown
            ? 'We could not confirm whether the request was updated. '
                  'Retrying the same action is safe.'
            : message,
      );
      await _load();
      return null;
    }
    final data = root['data'] is Map<String, dynamic>
        ? root['data'] as Map<String, dynamic>
        : root;
    final candidate = data['request'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(data['request'] as Map)
        : null;
    final expected = action == 'cancel' ? 'CANCELLED' : 'DECLINED';
    if (root['success'] == false ||
        candidate == null ||
        candidate['id']?.toString() != requestId ||
        candidate['status'] != expected) {
      onMessage(
        'We could not confirm whether the request was updated. '
        'Retrying the same action is safe.',
      );
      await _load();
      return null;
    }
    _operations.remove('$action:$requestId');
    setState(() {
      final index = _requests.indexWhere(
        (row) => row['id']?.toString() == requestId,
      );
      if (index >= 0) {
        _requests[index] = candidate;
      }
    });
    return action == 'cancel' ? 'Request cancelled' : 'Request declined';
  }

  Future<Map<String, dynamic>?> _resolveRequest({
    required String action,
    required String id,
    required FinancialOperationRef opRef,
  }) async {
    try {
      final response = await ref
          .read(apiClientProvider)
          .postFinancial(
            '/payment-requests/$id/$action',
            {},
            operationType: 'payment.request.$action',
            ref: opRef,
          );
      return {
        'statusCode': response.statusCode,
        'body': jsonDecode(response.body),
      };
    } on ApiException catch (error) {
      return {'statusCode': error.statusCode, 'body': <String, dynamic>{}};
    } catch (_) {
      // Network/timeout: outcome genuinely unknown. The ref stays armed —
      // the SAME retry reuses the SAME idempotency key.
      return {'statusCode': 0, 'body': <String, dynamic>{}};
    }
  }

  /// Detail surface built ONLY from the list DTO. The list carries no token
  /// material, so LINK requests honestly explain that the share link was
  /// issued at creation and — if lost — the documented recovery is to cancel
  /// and create a replacement. Nothing is fabricated or stored here.
  Future<void> _openDetail(Map<String, dynamic> request) async {
    AzamanHaptics.navigation();
    final colors = ref.read(themeProvider).colors;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.card,
      builder: (sheetContext) => _RequestDetailSheet(
        key: const ValueKey('payment-request-detail'),
        request: Map<String, dynamic>.from(request),
        viewerIsRequester: _viewerIsRequester,
        colors: colors,
        onResolve: ({required String action, required onMessage}) =>
            _resolve(request: request, action: action, onMessage: onMessage),
      ),
    );
    // The sheet may have changed the row (cancel/decline); the in-place
    // update already happened, nothing further to reload here.
  }

  /// What the pending requests add up to, in cedis, or null when any of them
  /// is not a plain cedi amount (an unknown stays unknown).
  ({int count, BigInt? total}) _pending() {
    var count = 0;
    var total = BigInt.zero;
    var known = true;
    for (final r in _requests) {
      if ((r['status']?.toString() ?? '').toUpperCase() != 'PENDING') continue;
      count++;
      final v = _pesewas(r);
      if (v == null) {
        known = false;
      } else {
        total += v;
      }
    }
    return (count: count, total: known ? total : null);
  }

  @override
  Widget build(BuildContext context) {
    final incoming = _direction == _RequestDirection.incoming;
    final pending = _pending();
    return AzTwoToneFrame(
      title: 'Requests',
      showBack: true,
      doodles: DoodlePage.bills,
      onBack: () {
        AzamanHaptics.navigation();
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AzRoutes.shell);
        }
      },
      onRefresh: _load,
      actions: [
        AzFrameIconButton(
          icon: HugeIconsStroke.refresh,
          label: 'Refresh requests',
          onTap: _load,
        ),
      ],
      upper: (context, tone) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  incoming ? 'Incoming requests' : 'Sent requests',
                  style: TextStyle(
                    color: tone.upper.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _loading || _error != null || _nextCursor != null
                        ? '\u{2014}'
                        : _cedis(pending.total),
                    style: AzText.money(
                      tone.upper.textPrimary,
                      size: 40,
                      weight: FontWeight.w600,
                      tracking: -0.8,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _loading
                      ? 'Checking your requests'
                      : _error != null
                      ? 'Pending total unavailable'
                      : _nextCursor != null
                      ? 'Load older requests for the full total'
                      : pending.count == 0
                      ? 'Nothing is waiting'
                      : '${pending.count} ${pending.count == 1 ? 'request' : 'requests'} pending',
                  style: TextStyle(
                    color: tone.upper.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          ActivityChips(
            labels: const ['Incoming', 'Sent'],
            selected: incoming ? 0 : 1,
            tone: tone,
            onSelect: (i) => _selectDirection(
              i == 0 ? _RequestDirection.incoming : _RequestDirection.outgoing,
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
      lower: (context, tone) {
        if (_loading) return ActivitySkeleton(tone: tone);
        if (_error != null) {
          return ActivityMessage(
            scene: AzStateScene.error,
            title: 'We could not load requests',
            body: _error!,
            tone: tone,
            actionLabel: 'Try again',
            onAction: _load,
          );
        }
        if (_requests.isEmpty) {
          return ActivityMessage(
            scene: AzStateScene.emptyBox,
            title: incoming ? 'No incoming requests' : 'No requests sent yet',
            body: incoming
                ? 'Requests from Azaman contacts will appear here, outside '
                      'your chats.'
                : 'Requests you create will be tracked here independently of '
                      'chat.',
            tone: tone,
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Container(
            key: const ValueKey('payment-requests-list'),
            clipBehavior: Clip.antiAlias,
            decoration: ShapeDecoration(
              color: tone.lowerCard,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(44),
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _requests.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 74),
                      child: Divider(
                        height: 1,
                        thickness: 0.5,
                        color: tone.lowerTrack,
                      ),
                    ),
                  _RequestRow(
                    name: _person(_requests[i]),
                    status: (_requests[i]['status']?.toString() ?? 'UNKNOWN')
                        .replaceAll('_', ' '),
                    terminal: _terminalStatuses.contains(
                      (_requests[i]['status']?.toString() ?? '').toUpperCase(),
                    ),
                    amount: _cedis(_pesewas(_requests[i])),
                    tone: tone,
                    onTap: () => _openDetail(_requests[i]),
                  ),
                ],
                if (_nextCursor != null)
                  TextButton(
                    onPressed: _loadingMore ? null : () => _load(older: true),
                    child: Text(
                      _loadingMore
                          ? 'Loading older requests…'
                          : _pageFailed
                          ? 'Retry older requests'
                          : 'Load older requests',
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({
    required this.name,
    required this.status,
    required this.terminal,
    required this.amount,
    required this.tone,
    required this.onTap,
  });

  final String name;
  final String status;
  final bool terminal;
  final String amount;
  final AzTwoTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lower = tone.lower;
    return Semantics(
      button: true,
      label: '$name, $amount, $status',
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                NameFace(
                  name: name,
                  muted: terminal ? tone.lowerSecondaryInk : null,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: lower.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        status,
                        style: TextStyle(
                          color: terminal
                              ? tone.lowerSecondaryInk
                              : lower.textPrimary.withValues(alpha: 0.75),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  amount,
                  textAlign: TextAlign.end,
                  style: AzText.money(
                    terminal ? tone.lowerSecondaryInk : lower.textPrimary,
                    size: 16,
                    weight: FontWeight.w600,
                    tracking: 0,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Request detail, built strictly from the actual list DTO. The requester
/// can cancel a pending request; the recipient can decline a pending
/// DIRECT request. LINK requests never fabricate a share URL — the sheet
/// states the documented recovery (cancel + create a replacement).
class _RequestDetailSheet extends StatefulWidget {
  const _RequestDetailSheet({
    super.key,
    required this.request,
    required this.viewerIsRequester,
    required this.colors,
    required this.onResolve,
  });

  final Map<String, dynamic> request;
  final bool viewerIsRequester;
  final AzamanColors colors;

  /// Runs the idempotent terminal operation. Returns a success message on
  /// 2xx (the row was already updated in place), or null after reporting an
  /// honest failure message via [onMessage].
  final Future<String?> Function({
    required String action,
    required void Function(String message) onMessage,
  })
  onResolve;

  @override
  State<_RequestDetailSheet> createState() => _RequestDetailSheetState();
}

class _RequestDetailSheetState extends State<_RequestDetailSheet> {
  String? _message;
  bool _working = false;

  bool get _pending =>
      (widget.request['status']?.toString() ?? '').toUpperCase() == 'PENDING';

  bool get _isDirect =>
      (widget.request['mode']?.toString() ?? '').toUpperCase() == 'DIRECT';

  String get _displayName {
    final who = widget.viewerIsRequester
        ? widget.request['recipient']
        : widget.request['requester'];
    if (who is Map) {
      final value = who['displayName'] ?? who['username'];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }
    final fallback = widget.viewerIsRequester
        ? widget.request['recipientDisplayName']
        : widget.request['requesterDisplayName'];
    if (fallback?.toString().trim().isNotEmpty == true) {
      return fallback.toString();
    }
    return widget.viewerIsRequester && !_isDirect
        ? 'Anyone with the link'
        : 'Azaman contact';
  }

  Future<void> _run(String action) async {
    if (_working) return;
    setState(() {
      _working = true;
      _message = null;
    });
    final result = await widget.onResolve(
      action: action,
      onMessage: (message) {
        if (mounted) {
          setState(() => _message = message);
        }
      },
    );
    if (!mounted) return;
    if (result != null) {
      AzamanHaptics.confirm();
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(azMessage(result));
      return;
    }
    setState(() => _working = false);
  }

  String? _date(String key) {
    final raw = widget.request[key];
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw.toString());
    if (parsed == null) return raw.toString();
    return DateFormat('d MMM y, HH:mm').format(parsed.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final amount = _cedis(_pesewas(widget.request));
    final status = (widget.request['status']?.toString() ?? 'UNKNOWN')
        .replaceAll('_', ' ');
    final canCancel = widget.viewerIsRequester && _pending;
    final canDecline = !widget.viewerIsRequester && _pending && _isDirect;
    final missingLink = widget.viewerIsRequester && !_isDirect && _pending;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AzSpace.lg,
            AzSpace.lg,
            AzSpace.lg,
            AzSpace.xl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.viewerIsRequester
                          ? 'Request to $_displayName'
                          : 'Request from $_displayName',
                      style: AzText.title.copyWith(color: colors.textPrimary),
                    ),
                  ),
                  const SizedBox(width: AzSpace.sm),
                  Text(
                    amount,
                    style: AzText.title.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AzSpace.md),
              Container(
                padding: const EdgeInsets.all(AzSpace.md),
                decoration: BoxDecoration(
                  color: colors.softSurface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  children: [
                    _DetailRow(label: 'Status', value: status),
                    _DetailRow(
                      label: 'Type',
                      value: _isDirect
                          ? 'Direct request'
                          : 'Shareable link request',
                    ),
                    if (_date('createdAt') != null)
                      _DetailRow(label: 'Created', value: _date('createdAt')!),
                    if (_date('expiresAt') != null)
                      _DetailRow(label: 'Expires', value: _date('expiresAt')!),
                    if (_date('resolvedAt') != null)
                      _DetailRow(
                        label: 'Resolved',
                        value: _date('resolvedAt')!,
                      ),
                    _DetailRow(
                      label: 'Request ID',
                      value: widget.request['id']?.toString() ?? 'Unavailable',
                    ),
                  ],
                ),
              ),
              if (missingLink) ...[
                const SizedBox(height: AzSpace.md),
                Text(
                  'The share link for this request was shown when it was '
                  'created and is not stored anywhere. If you lost it, cancel '
                  'this request and create a replacement.',
                  style: AzText.bodyS.copyWith(color: colors.textSecondary),
                ),
              ],
              if (_message != null) ...[
                const SizedBox(height: AzSpace.md),
                Text(
                  _message!,
                  style: AzText.bodyS.copyWith(color: colors.danger),
                ),
              ],
              if (canCancel || canDecline) ...[
                const SizedBox(height: AzSpace.md),
                Row(
                  children: [
                    if (canCancel)
                      Expanded(
                        child: _DetailActionButton(
                          key: const ValueKey('payment-request-cancel'),
                          label: _working ? 'Cancelling…' : 'Cancel request',
                          danger: true,
                          enabled: !_working,
                          onPressed: () => _run('cancel'),
                          colors: colors,
                        ),
                      ),
                    if (canDecline)
                      Expanded(
                        child: _DetailActionButton(
                          key: const ValueKey('payment-request-decline'),
                          label: _working ? 'Declining…' : 'Decline request',
                          danger: true,
                          enabled: !_working,
                          onPressed: () => _run('decline'),
                          colors: colors,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailActionButton extends StatelessWidget {
  const _DetailActionButton({
    super.key,
    required this.label,
    required this.danger,
    required this.enabled,
    required this.onPressed,
    required this.colors,
  });

  final String label;
  final bool danger;
  final bool enabled;
  final VoidCallback onPressed;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onPressed : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 48,
          margin: const EdgeInsets.symmetric(horizontal: AzSpace.xs),
          decoration: BoxDecoration(
            color: enabled
                ? colors.danger.withValues(alpha: 0.12)
                : colors.softSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: enabled
                  ? colors.danger.withValues(alpha: 0.4)
                  : colors.border,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AzText.body.copyWith(
              color: enabled ? colors.danger : colors.textTertiary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: AzText.bodyS.copyWith(
                color: colors.colorScheme.onSurface.withValues(alpha: 0.62),
              ),
            ),
          ),
          const SizedBox(width: AzSpace.sm),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AzText.body.copyWith(
                color: colors.colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
