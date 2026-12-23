import 'dart:convert';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> showOwnerRoutes(BuildContext context, String business) =>
    AzamanSheet.showPanel<void>(
      context,
      builder: (_, scroll) => OwnerRoutes(business, scroll),
    );

class OwnerRoutes extends ConsumerStatefulWidget {
  const OwnerRoutes(this.business, this.scroll, {super.key});
  final String business;
  final ScrollController scroll;
  @override
  ConsumerState<OwnerRoutes> createState() => _Routes();
}

class _Routes extends ConsumerState<OwnerRoutes> {
  static const path = '/business-os/transit/routes';
  final from = TextEditingController(),
      to = TextEditingController(),
      fare = TextEditingController();
  List<Map>? routes;
  bool busy = false, editing = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    from.dispose();
    to.dispose();
    fare.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .get(path, headers: workplaceHeaders(widget.business));
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data['success'] != true) throw const FormatException();
      if (mounted) {
        setState(() => routes = (data['templates'] as List).cast<Map>());
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Could not load routes.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final origin = from.text.trim(),
        destination = to.text.trim(),
        price = fare.text.trim();
    if (origin.isEmpty ||
        destination.isEmpty ||
        origin.toLowerCase() == destination.toLowerCase()) {
      setState(() => error = 'Choose two different stops.');
      return;
    }
    if (!RegExp(r'^\d{1,12}(\.\d{1,2})?$').hasMatch(price) ||
        double.parse(price) <= 0) {
      setState(() => error = 'Enter a positive fare in cedis.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final response = await ref.read(apiClientProvider).post(path, {
        'origin': origin,
        'destination': destination,
        'name': '$origin to $destination',
        'typicalFareGhs': price,
      }, headers: workplaceHeaders(widget.business));
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      final item = data['template'] as Map;
      if (data['success'] != true ||
          item['businessProfileId'] != widget.business ||
          item['id'] == null ||
          item['origin'] != origin ||
          item['destination'] != destination) {
        throw const FormatException();
      }
      if (mounted) {
        setState(() {
          routes = [item, ...?routes];
          editing = false;
          from.clear();
          to.clear();
          fare.clear();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          error = 'Save unconfirmed. Refresh the list before trying again.';
          editing = false;
          routes = null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    controller: widget.scroll,
    padding: EdgeInsets.fromLTRB(
      20,
      16,
      20,
      32 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    children: [
      Text('Routes', style: Theme.of(context).textTheme.titleLarge),
      const Text(
        'Save regular journeys here. Schedule departures in the business portal.',
      ),
      if (busy) const LinearProgressIndicator(),
      if (error != null) Text(error!),
      if (routes == null && !busy)
        TextButton(onPressed: load, child: const Text('Refresh routes')),
      if (editing) ...[
        TextField(
          controller: from,
          enabled: !busy,
          maxLength: 95,
          decoration: const InputDecoration(labelText: 'From'),
        ),
        TextField(
          controller: to,
          enabled: !busy,
          maxLength: 95,
          decoration: const InputDecoration(labelText: 'To'),
        ),
        TextField(
          controller: fare,
          enabled: !busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Usual fare (GHS)'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: const Text('Save route'),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () => setState(() {
                  editing = false;
                  error = null;
                }),
          child: const Text('Cancel'),
        ),
      ] else if (routes != null) ...[
        FilledButton(
          onPressed: () => setState(() => editing = true),
          child: const Text('Add route'),
        ),
        if (routes!.isEmpty) const Text('No routes saved yet.'),
        for (final r in routes!)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${r['origin']} → ${r['destination']}'),
            subtitle: Text(
              r['typicalFareGhs'] == null ? '—' : 'GH₵ ${r['typicalFareGhs']}',
            ),
            trailing: TextButton(
              onPressed: () {
                from.text = r['destination'];
                to.text = r['origin'];
                fare.clear();
                setState(() => editing = true);
                widget.scroll.jumpTo(0);
              },
              child: const Text('Set return'),
            ),
          ),
      ],
    ],
  );
}
