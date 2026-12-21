import 'dart:async';
import 'dart:convert';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class OrderComparison extends ConsumerStatefulWidget {
  const OrderComparison(this.businessId, {super.key});
  final String businessId;
  @override
  ConsumerState<OrderComparison> createState() => _OrderComparisonState();
}

class _OrderComparisonState extends ConsumerState<OrderComparison> {
  String? date;
  Map? report;
  bool month = false, busy = false, failed = false;
  Timer? refresh;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    _load();
    refresh = Timer.periodic(const Duration(minutes: 1), (_) {
      if (date == null &&
          !busy &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        _load();
      }
    });
  }

  @override
  void didUpdateWidget(OrderComparison old) {
    super.didUpdateWidget(old);
    if (old.businessId != widget.businessId) {
      report = null;
      _load();
    }
  }

  @override
  void dispose() {
    refresh?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++revision;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .get(
            '/business/order-report${date == null ? '' : '?date=$date'}',
            headers: workplaceHeaders(widget.businessId),
          );
      final data = jsonDecode(response.body);
      final r = data['report'] as Map;
      if (data['success'] != true ||
          r['currency'] != 'GHS' ||
          (date != null && r['date'] != date) ||
          r['monthToDate'] is! Map) {
        throw const FormatException();
      }
      if (mounted && request == revision) {
        setState(() {
          report = r;
          busy = false;
        });
      }
    } catch (_) {
      if (mounted && request == revision) {
        setState(() {
          failed = true;
          busy = false;
          report = null;
        });
      }
    }
  }

  Future<void> _pick() async {
    final now = DateTime.now().toUtc();
    final today = DateTime(now.year, now.month, now.day);
    final chosen = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today,
      initialDate: date == null ? today : DateTime.parse(date!),
      helpText: 'Order date in Ghana',
    );
    if (chosen == null || !mounted) return;
    date = chosen == today ? null : chosen.toIso8601String().split('T').first;
    report = null;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(themeProvider).colors;
    final r = report;
    final Map? m = month ? (r?['monthToDate'] as Map?) : r;
    String day(Object? value) {
      final d = DateTime.tryParse('$value');
      return d == null
          ? '—'
          : '${MaterialLocalizations.of(context).formatMediumDate(d)} ${d.year}';
    }

    Widget period(bool prior) {
      final amount = m?[prior ? 'previousRevenueGhs' : 'revenueGhs'];
      final missing =
          m?[prior ? 'previousCompletedWithoutCedi' : 'completedWithoutCedi'];
      final placed = m?[prior ? 'previousOrders' : 'orders'];
      final completed = m?[prior ? 'previousCompleted' : 'completed'];
      final until = day(r?[prior ? 'previousDate' : 'date']);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              month
                  ? '${day(m?[prior ? 'previousFrom' : 'from'])} – $until'
                  : until,
              style: TextStyle(color: c.textSecondary),
            ),
            Text(
              amount == null ? '—' : 'GH₵ $amount',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text('${placed ?? '—'} placed · ${completed ?? '—'} completed'),
            if (missing is int && missing > 0)
              Text('Excluded from revenue · $missing without cedi amounts'),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        const Text(
          'Business orders only. Separate bookings, fares and restaurant tabs are excluded.',
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: _pick,
              child: Text(date == null ? 'Choose date' : day(date)),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      date = null;
                      report = null;
                      _load();
                    },
              child: Text(date == null ? 'Refresh today' : 'Today'),
            ),
          ],
        ),
        if (busy) const LinearProgressIndicator(),
        if (failed)
          TextButton(
            onPressed: _load,
            child: const Text('Report unavailable. Retry'),
          ),
        if (r != null) ...[
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Day'),
                selected: !month,
                onSelected: (_) => setState(() => month = false),
              ),
              ChoiceChip(
                label: const Text('Month to date'),
                selected: month,
                onSelected: (_) => setState(() => month = true),
              ),
            ],
          ),
          period(false),
          const Text(
            'Previous month',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          period(true),
          Text(
            r['inProgress'] == true
                ? 'Today is still in progress in Ghana. Last month includes the whole comparison day.'
                : 'Ghana time. Completions include orders placed earlier.',
            style: TextStyle(color: c.textSecondary),
          ),
        ],
      ],
    );
  }
}
