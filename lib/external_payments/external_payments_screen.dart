import 'dart:math' as math;
import 'package:azaman/widgets/security/owner_proof.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderScope, Consumer;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';

import 'package:azaman/providers/transaction_history_provider.dart'
    show TransactionRecord;
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/screens/activity/transaction_receipt_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/utils/amount_input.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/send/pay_note_sheet.dart';
import 'package:azaman/widgets/send/recipient_selector_sheet.dart';
import 'package:azaman/widgets/send/send_party.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/momo_check.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import 'external_payments_api.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

part 'external_payment_composer.dart';
part 'chat_request_sheet.dart';
part 'external_payment_detail.dart';
part 'external_payment_forms.dart';

/// An unfinished request lives only in this chat. Reopening the same draft
/// after a lost response must reuse its original operation identifier.
class ChatRequestDraft {
  final input = ValueNotifier((raw: '', note: ''));
  final ids = <(String, String, String), String>{};

  void dispose() {
    ids.clear();
    input.dispose();
  }
}

Future<ExternalPayment?> showChatRequest(
  BuildContext context, {
  required String accountId,
  required String friendshipId,
  required String friendName,
  required ChatRequestDraft draft,
  ExternalPaymentsApi? api,
}) async {
  if (friendshipId.trim().isEmpty || accountId.trim().isEmpty) return null;
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(authProvider).user?.id != accountId) return null;
  final tier = azReducedMotion(context)
      ? AzTier.still
      : container.read(azBaseTierProvider);
  return showModalBottomSheet<ExternalPayment>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    enableDrag: false,
    isDismissible: false,
    sheetAnimationStyle: tier == AzTier.still
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: Duration(milliseconds: tier == AzTier.full ? 290 : 150),
            reverseDuration: Duration(
              milliseconds: tier == AzTier.full ? 210 : 120,
            ),
          ),
    builder: (_) => _RequestOwner(
      accountId: accountId,
      child: _PaymentComposer(
        api: api ?? ExternalPaymentsApi(),
        kind: 'REQUEST',
        friendshipId: friendshipId,
        friendName: friendName,
        chatSheet: true,
        chatDraft: draft.input,
        chatIds: draft.ids,
      ),
    ),
  );
}

// A route above the thread must never unlock an old conversation for a
// different account, even if the navigator survives a change of session.
class _RequestOwner extends StatelessWidget {
  const _RequestOwner({required this.accountId, required this.child});
  final String accountId;
  final Widget child;

  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      if (ref.watch(authProvider.select((a) => a.user?.id)) != accountId) {
        return Material(
          child: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close request'),
            ),
          ),
        );
      }
      return MoneyRouteGuard(child: child);
    },
  );
}

Future<void> openChatRequestDetail(
  BuildContext context,
  ExternalPayment record, {
  ExternalPaymentsApi? api,
}) async {
  final account = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(authProvider).user?.id;
  if (account == null ||
      account.isEmpty ||
      record.id.isEmpty ||
      record.friendshipId.isEmpty ||
      record.archived ||
      record.kind != 'REQUEST') {
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _RequestOwner(
        accountId: account,
        child: _PaymentDetail(
          api: api ?? ExternalPaymentsApi(),
          id: record.id,
          expectedFriendship: record.friendshipId,
        ),
      ),
    ),
  );
}

/// The price a shop offered for [orderId], to take or to leave.
Future<void> openShopPrice(BuildContext context, String orderId) =>
    _openPaymentPage<void>(
      context,
      _PaymentDetail(api: ExternalPaymentsApi(shop: true), id: orderId),
    );

class ShopReceiptButton extends StatelessWidget {
  const ShopReceiptButton({super.key, required this.orderId, this.api});
  final ExternalPaymentsApi? api;
  final String orderId;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => _openPaymentPage<void>(
      context,
      _PaymentDetail(api: api ?? ExternalPaymentsApi(shop: true), id: orderId),
    ),
    child: const Text('Quote and payment details'),
  );
}

class ExternalPaymentsScreen extends StatefulWidget {
  const ExternalPaymentsScreen({
    super.key,
    this.friendshipId,
    this.friendName,
    this.initialKind,
    this.api,
  });

  final String? friendshipId;
  final String? friendName;
  final String? initialKind;
  final ExternalPaymentsApi? api;

  @override
  State<ExternalPaymentsScreen> createState() => _ExternalPaymentsScreenState();
}

class _ExternalPaymentsScreenState extends State<ExternalPaymentsScreen> {
  late final _api = widget.api ?? ExternalPaymentsApi();
  final _shopRecords = <ExternalPayment>[];
  String? _shopCursor;
  final _records = <ExternalPayment>[];
  final _transactions = <TransactionRecord>[];
  String? _cursor;
  String? _transactionsCursor;
  String? _error;
  bool _errorOnMore = false;
  bool _loading = false;
  int _generation = 0;

  /// Azaman's own ledger is not split by friend, so a friend's page shows only
  /// the records shared with that friend.
  bool get _showsTransactions => widget.friendshipId == null;
  bool get _hasMore =>
      _shopCursor != null || _cursor != null || _transactionsCursor != null;

  @override
  void initState() {
    super.initState();
    final kind = widget.initialKind;
    if (kind != null && (kind == 'SEND' || kind == 'REQUEST')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _compose(kind, direct: true);
      });
    } else {
      _load();
    }
  }

  /// Loads all lists afresh, or the next page of whichever list is holding
  /// the timeline back. One list failing never hides the other.
  Future<void> _load({bool more = false}) async {
    if (more && (_loading || !_hasMore)) return;
    // A list that never loaded must not be passed over by paging the other.
    if (_error != null && !_errorOnMore) more = false;
    // A refresh replaces a load in progress, whose answer is then dropped.
    final generation = ++_generation;
    final floor = _pageBoundary;
    final loadsRecords = !more || (_cursor != null && _recordsTail == floor);
    final loadsShop =
        _showsTransactions &&
        (!more || (_shopCursor != null && _shopTail == floor));
    final loadsTransactions =
        _showsTransactions &&
        (!more || (_transactionsCursor != null && _transactionsTail == floor));
    setState(() {
      _loading = true;
      _error = null;
    });
    final errors = <String>{};

    Future<void> run(String action, Future<void> Function() load) async {
      try {
        await load();
      } catch (error) {
        errors.add(_paymentError(error, action));
      }
    }

    await Future.wait([
      if (loadsRecords)
        run('load payment records', () async {
          final page = await _api.list(
            friendshipId: widget.friendshipId,
            cursor: more ? _cursor : null,
          );
          if (!mounted || generation != _generation) return;
          setState(() {
            if (!more) _records.clear();
            final existingIds = _records.map((record) => record.id).toSet();
            _records.addAll(
              page.records.where((record) => existingIds.add(record.id)),
            );
            _cursor = page.nextCursor;
          });
        }),
      if (loadsShop)
        run('load your store payments', () async {
          final page = await _api.shopPayments.list(
            cursor: more ? _shopCursor : null,
          );
          if (!mounted || generation != _generation) return;
          setState(() {
            if (!more) _shopRecords.clear();
            final ids = _shopRecords.map((record) => record.id).toSet();
            _shopRecords.addAll(
              page.records.where(
                (record) => record.kind == 'SHOP' && ids.add(record.id),
              ),
            );
            _shopCursor = page.nextCursor;
          });
        }),
      if (loadsTransactions)
        run('load your other transactions', () async {
          final page = await _api.transactions(
            cursor: more ? _transactionsCursor : null,
          );
          if (!mounted || generation != _generation) return;
          setState(() {
            if (!more) _transactions.clear();
            final existingIds = _transactions.map((entry) => entry.id).toSet();
            _transactions.addAll(
              page.records.where((entry) => existingIds.add(entry.id)),
            );
            _transactionsCursor = page.nextCursor;
          });
        }),
    ]);
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = false;
      _error = errors.isEmpty ? null : errors.join('\n');
      _errorOnMore = more;
    });
  }

  /// How far back each unfinished list reaches; null once a list is complete.
  DateTime? get _recordsTail =>
      _cursor == null ? null : _records.lastOrNull?.createdAt;
  DateTime? get _transactionsTail =>
      _transactionsCursor == null ? null : _transactions.lastOrNull?.createdAt;

  DateTime? get _shopTail =>
      _shopCursor == null ? null : _shopRecords.lastOrNull?.createdAt;
  DateTime? get _pageBoundary =>
      ([?_recordsTail, ?_transactionsTail, ?_shopTail]..sort()).lastOrNull;

  /// Older entries wait until every unfinished source has reached their date.
  List<(DateTime, Object)> get _timeline {
    final floor = _pageBoundary;
    final rows = <(DateTime, Object)>[
      for (final record in _shopRecords) (record.createdAt, record),
      for (final record in _records) (record.createdAt, record),
      for (final entry in _transactions) (entry.createdAt, entry),
    ];
    if (floor != null) rows.removeWhere((row) => row.$1.isBefore(floor));
    return rows..sort((a, b) => b.$1.compareTo(a.$1));
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 320 &&
        _error == null) {
      _load(more: true);
    }
    return false;
  }

  Future<void> _detail(String id, {bool shop = false}) async {
    await _openPaymentPage<void>(
      context,
      _PaymentDetail(api: shop ? _api.shopPayments : _api, id: id),
    );
    if (mounted) await _load();
  }

  Future<void> _compose(String kind, {bool direct = false}) async {
    final record = await _openPaymentPage<ExternalPayment>(
      context,
      _PaymentComposer(
        api: _api,
        kind: kind,
        friendshipId: widget.friendshipId,
        friendName: widget.friendName,
      ),
    );
    if (!mounted) return;
    if (record != null) {
      await _detail(record.id);
    } else if (direct && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: _page(context),
      );

  Widget _page(BuildContext context) => AzTwoToneFrame(
    title: 'Payment records',
    pinUpper:
        MediaQuery.sizeOf(context).height >= 600 &&
        MediaQuery.textScalerOf(context).scale(1) <= 1.25,
    onRefresh: _load,
    upper: (context, tone) => _paymentContent([
      Text(
        widget.friendName == null
            ? 'Record payments made through MoMo or a bank.'
            : 'Payments with ${widget.friendName}',
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(color: tone.upper.textPrimary),
      ),
      const Text(
        'Azaman records these payments. You send money through your provider.',
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton(
            onPressed: () => _compose('SEND'),
            child: const Text('Record a payment'),
          ),
          OutlinedButton(
            onPressed: () => _compose('REQUEST'),
            child: const Text('Request a payment'),
          ),
        ],
      ),
      TextButton.icon(
        onPressed: () => _openPaymentPage<ReceivingMethod>(
          context,
          _ReceivingDetails(api: _api),
        ),
        icon: const Icon(HugeIconsStroke.settings01),
        label: const Text('Receiving details'),
      ),
    ]),
    lower: (context, tone) => _paymentContent([
      if (_loading &&
          _records.isEmpty &&
          _shopRecords.isEmpty &&
          _transactions.isEmpty)
        const AzLoadingRows(),
      if (_error != null) ...[
        _PaymentError(_error!),
        OutlinedButton(
          onPressed: () => _load(more: _errorOnMore),
          child: const Text('Retry'),
        ),
      ],
      if (!_loading &&
          _error == null &&
          _records.isEmpty &&
          _shopRecords.isEmpty &&
          _transactions.isEmpty)
        const Text('No payment records yet.'),
      ..._rows(tone),
      if (_hasMore)
        OutlinedButton(
          onPressed: _loading ? null : () => _load(more: true),
          child: Text(_loading ? 'Loading…' : 'Load more'),
        ),
      if (_showsTransactions)
        TextButton(
          onPressed: () => context.push(AzRoutes.storefrontOrderHistory),
          child: const Text('Shop order payments are in My orders'),
        ),
    ]),
  );

  List<Widget> _rows(AzTwoTone tone) {
    final widgets = <Widget>[];
    String? day;
    for (final (at, row) in _timeline) {
      final local = at.toLocal();
      final label = dayHeaderLabel(
        DateTime(local.year, local.month, local.day),
      );
      if (label != day) {
        day = label;
        widgets.add(
          Semantics(
            header: true,
            child: Text(
              label,
              style: TextStyle(
                color: tone.lowerInk,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
      }
      if (row is ExternalPayment) {
        widgets.add(
          _recordCard(
            tone,
            amount: 'GH₵ ${row.amount}',
            title: row.archived
                ? (row.isPayer ? 'Payment as payer' : 'Payment as recipient')
                : '${_paymentDirection(row)} ${row.otherName ?? '—'}',
            detail: row.archived
                ? 'Archived. This chat is no longer active'
                : row.description,
            status: _paymentStatus(row),
            onTap: row.archived
                ? null
                : () => _detail(row.id, shop: row.kind == 'SHOP'),
          ),
        );
      } else if (row is TransactionRecord) {
        final entry = ActivityEntry(row);
        widgets.add(
          _recordCard(
            tone,
            // The recorded cedi figure, or a dash when the ledger has none.
            amount: cediLabel(entry.ghs),
            title: entry.title,
            detail: entry.subtitle == entry.title ? null : entry.subtitle,
            status: entry.status == ActivityStatus.completed
                ? 'Completed'
                : entry.statusWord ?? '\u2014',
            onTap: () => TransactionReceiptScreen.open(context, entry),
          ),
        );
      }
    }
    return widgets;
  }

  Widget _recordCard(
    AzTwoTone tone, {
    required String amount,
    required String title,
    required String? detail,
    required String status,
    required VoidCallback? onTap,
  }) => AzFrameCard(
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          amount,
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(color: tone.lowerInk),
        ),
        Text(title),
        if (detail != null) Text(detail),
        Text(status, style: TextStyle(color: tone.lowerSecondaryInk)),
      ],
    ),
  );
}

Future<T?> _openPaymentPage<T>(BuildContext context, Widget page) =>
    Navigator.of(
      context,
    ).push<T>(MaterialPageRoute(builder: (_) => MoneyRouteGuard(child: page)));

Widget _paymentContent(List<Widget> children) => Builder(
  builder: (context) {
    final theme = Theme.of(context);
    final ink = HomePanelScope.maybeOf(context)?.textPrimary;
    const target = Size(48, 48);
    final paymentTheme = theme.copyWith(
      // Material cards establish their own text style inside the two-tone
      // frame. Use the panel ink even when the app theme has opposite contrast.
      textTheme: theme.textTheme.apply(bodyColor: ink, displayColor: ink),
      filledButtonTheme: FilledButtonThemeData(
        style:
            theme.filledButtonTheme.style?.copyWith(
              minimumSize: const WidgetStatePropertyAll(target),
            ) ??
            FilledButton.styleFrom(minimumSize: target),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style:
            theme.outlinedButtonTheme.style?.copyWith(
              minimumSize: const WidgetStatePropertyAll(target),
            ) ??
            OutlinedButton.styleFrom(minimumSize: target),
      ),
      textButtonTheme: TextButtonThemeData(
        style:
            theme.textButtonTheme.style?.copyWith(
              minimumSize: const WidgetStatePropertyAll(target),
            ) ??
            TextButton.styleFrom(minimumSize: target),
      ),
    );
    return Theme(
      data: paymentTheme,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: ink),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: children,
          ),
        ),
      ),
    );
  },
);

class _PaymentError extends StatelessWidget {
  const _PaymentError(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

String _paymentError(Object error, String action) {
  if (error is ApiException) {
    if (error.code == 'METHOD_REQUIRED') {
      return 'The recipient needs to add receiving details before you can create this record.';
    }
    return error.message;
  }
  return 'Couldn’t $action. Try again.';
}

String _paymentStatus(ExternalPayment record) => switch (record.status) {
  'AWAITING_PROOF' => 'Waiting for receipt',
  'AWAITING_RECIPIENT' => 'Waiting for recipient review',
  'RECIPIENT_CONFIRMED' => 'Confirmed by recipient',
  'DISPUTED' => 'Disputed by recipient',
  _ => '—',
};

String _paymentDirection(ExternalPayment record) =>
    switch ((record.kind, record.role)) {
      ('SHOP', 'PAYER') => 'Order from',
      ('SEND', 'PAYER') => 'Payment to',
      ('SEND', 'RECIPIENT') => 'Payment from',
      ('REQUEST', 'PAYER') => 'Requested by',
      ('REQUEST', 'RECIPIENT') => 'Requested from',
      _ => '—',
    };

String _channelName(String channel) => switch (channel) {
  'MOMO' => 'Mobile money',
  'BANK' => 'Bank transfer',
  _ => '—',
};

String _localDate(BuildContext context, DateTime? date) {
  if (date == null) return '—';
  final local = date.toLocal();
  final strings = MaterialLocalizations.of(context);
  final time = TimeOfDay.fromDateTime(local);
  return '${strings.formatMediumDate(local)} · ${strings.formatTimeOfDay(time)}';
}
