import 'dart:typed_data';
import 'package:azaman/widgets/home/money_route_guard.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import 'external_payments_api.dart';

part 'external_payment_detail.dart';
part 'external_payment_forms.dart';

class ShopReceiptButton extends StatelessWidget {
  const ShopReceiptButton({super.key, required this.orderId, this.api});
  final ExternalPaymentsApi? api;
  final String orderId;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => _openPaymentPage<void>(
      context,
      MoneyRouteGuard(
        child: _PaymentDetail(
          api: api ?? ExternalPaymentsApi(shop: true),
          id: orderId,
        ),
      ),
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
  final _records = <ExternalPayment>[];
  String? _cursor;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
    final kind = widget.initialKind;
    if (kind != null && (kind == 'SEND' || kind == 'REQUEST')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _compose(kind);
      });
    }
  }

  Future<void> _load({bool more = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _api.list(
        friendshipId: widget.friendshipId,
        cursor: more ? _cursor : null,
      );
      if (!mounted) return;
      setState(() {
        if (!more) _records.clear();
        final existingIds = _records.map((record) => record.id).toSet();
        _records.addAll(
          page.records.where((record) => existingIds.add(record.id)),
        );
        _cursor = page.nextCursor;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = _paymentError(error, 'load payment records'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _detail(String id) async {
    await _openPaymentPage<void>(context, _PaymentDetail(api: _api, id: id));
    if (mounted) await _load();
  }

  Future<void> _compose(String kind) async {
    final record = await _openPaymentPage<ExternalPayment>(
      context,
      _PaymentForm(
        api: _api,
        mode: kind,
        friendshipId: widget.friendshipId,
        friendName: widget.friendName,
      ),
    );
    if (!mounted) return;
    if (record != null) {
      await _detail(record.id);
    } else {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) => AzTwoToneFrame(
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
      if (_loading && _records.isEmpty)
        const Center(child: CircularProgressIndicator()),
      if (_error != null) ...[
        _PaymentError(_error!),
        OutlinedButton(onPressed: () => _load(), child: const Text('Retry')),
      ],
      if (!_loading && _error == null && _records.isEmpty)
        const Text('No payment records yet.'),
      for (final record in _records)
        AzFrameCard(
          onTap: () => _detail(record.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'GH₵ ${record.amount}',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(color: tone.lowerInk),
              ),
              Text('${_paymentDirection(record)} ${record.otherName ?? '—'}'),
              Text(record.description),
              Text(
                _paymentStatus(record),
                style: TextStyle(color: tone.lowerSecondaryInk),
              ),
            ],
          ),
        ),
      if (_cursor != null)
        OutlinedButton(
          onPressed: _loading ? null : () => _load(more: true),
          child: Text(_loading ? 'Loading…' : 'Load more'),
        ),
    ]),
  );
}

Future<T?> _openPaymentPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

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
