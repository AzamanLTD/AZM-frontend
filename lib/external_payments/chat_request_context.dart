import 'package:azaman/external_payments/external_payments_api.dart';
import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

final chatRequestApiProvider = Provider<ExternalPaymentsApi>(
  (ref) => ExternalPaymentsApi(),
);

typedef _Scope = (String, String);

final _canRead = Provider.autoDispose.family<bool, _Scope>((ref, scope) {
  final (member, unconfirmed) = ref.watch(
    authProvider.select((auth) => (auth.user?.id, auth.sessionUnconfirmed)),
  );
  return scope.$1.trim().isNotEmpty &&
      scope.$2.trim().isNotEmpty &&
      scope.$2.trim() == scope.$2 &&
      member == scope.$1 &&
      !unconfirmed &&
      ref.watch(moneyAccessProvider).canViewMoney;
});

// Never keep proof, account details or dispute data in chat state. The
// protected details route fetches a fresh record when the person opens it.
ExternalPayment _preview(ExternalPayment row) => ExternalPayment.fromJson({
  'id': row.id,
  'friendshipId': row.friendshipId,
  'kind': row.kind,
  'role': row.role,
  'amount': row.amount,
  'description': row.description,
  'status': row.status,
  'version': row.version,
  'createdAt': row.createdAt.toIso8601String(),
  'updatedAt': row.updatedAt.toIso8601String(),
});

/// Only the most recent page belongs in conversation context. Older entries
/// stay available in Records without loading the whole ledger on every resume.
final chatRequestsProvider = FutureProvider.autoDispose
    .family<ExternalPayment?, _Scope>((ref, scope) async {
      if (!ref.watch(_canRead(scope))) return null;
      var obsolete = false;
      ref.onDispose(() => obsolete = true);
      final page = await ref
          .watch(chatRequestApiProvider)
          .list(friendshipId: scope.$2);
      if (obsolete || !ref.read(_canRead(scope))) {
        return null;
      }
      // The server orders by its descending record sequence. Never promote
      // an older request merely because someone recently uploaded proof.
      for (final row in page.records) {
        if (row.friendshipId == scope.$2 &&
            row.kind == 'REQUEST' &&
            !row.archived &&
            row.id.trim().isNotEmpty &&
            (row.role == 'PAYER' || row.role == 'RECIPIENT') &&
            (row.status == 'AWAITING_PROOF' ||
                row.status == 'AWAITING_RECIPIENT')) {
          return _preview(row);
        }
      }
      return null;
    });

class ChatRequestContext extends ConsumerStatefulWidget {
  const ChatRequestContext({
    super.key,
    required this.friendshipId,
    required this.friendName,
    required this.accountId,
    this.freshId,
  });

  final String friendshipId;
  final String friendName;
  final String accountId;
  final String? freshId;

  @override
  ConsumerState<ChatRequestContext> createState() => _ChatRequestContextState();
}

class _ChatRequestContextState extends ConsumerState<ChatRequestContext>
    with WidgetsBindingObserver {
  _Scope get _scope => (widget.accountId, widget.friendshipId);
  (_Scope, String, int)? _dismissed;
  final _seen = <(_Scope, String)>{};
  bool _opening = false;
  bool _keyboard = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard = View.of(context).viewInsets.bottom > 0;
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    // A resizing Scaffold consumes its bottom inset before the chat sees
    // MediaQuery. Observe the actual view and rebuild only at the edges.
    final open = View.of(context).viewInsets.bottom > 0;
    if (open != _keyboard) setState(() => _keyboard = open);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _open(_Scope scope, ExternalPayment row) async {
    if (_opening ||
        scope != _scope ||
        !ref.read(_canRead(scope)) ||
        ModalRoute.of(context)?.isCurrent == false ||
        !identical(ref.read(chatRequestsProvider(scope)).asData?.value, row)) {
      return;
    }
    _opening = true;
    try {
      await openChatRequestDetail(
        context,
        row,
        api: ref.read(chatRequestApiProvider),
      );
    } finally {
      _opening = false;
      if (mounted && scope == _scope) {
        ref.invalidate(chatRequestsProvider(scope));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = _scope;
    if (!ref.watch(_canRead(scope))) {
      return const SizedBox.shrink();
    }
    final result = ref.watch(chatRequestsProvider(scope));
    final row = result.asData?.value;
    final size = MediaQuery.sizeOf(context);
    if (row == null ||
        result.isLoading ||
        result.hasError ||
        _keyboard ||
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        size.height < 500 ||
        size.width < 300) {
      return const SizedBox.shrink();
    }
    final key = (scope, row.id, row.version);
    if (_dismissed == key) return const SizedBox.shrink();
    final first = _seen.add((scope, row.id));
    final isMe = row.role == 'RECIPIENT';
    final status = row.status == 'AWAITING_PROOF'
        ? (isMe ? 'Waiting for receipt' : 'Add receipt')
        : (isMe ? 'Review receipt' : 'Waiting for review');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        textDirection: isMe ? TextDirection.rtl : TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (size.height * .28).clamp(120.0, 196.0).toDouble(),
              ),
              child: SingleChildScrollView(
                key: ValueKey(key),
                primary: false,
                child: Semantics(
                  button: true,
                  hint: 'Open request details',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _open(scope, row),
                    child: ChatRequestTicket(
                      name: widget.friendName,
                      amount: row.amount,
                      note: row.description,
                      status: status,
                      isMe: isMe,
                      animateEntry: first && widget.freshId == row.id,
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss request preview',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => setState(() => _dismissed = key),
            icon: const Icon(HugeIconsStroke.cancel01, size: 18),
          ),
        ],
      ),
    );
  }
}
