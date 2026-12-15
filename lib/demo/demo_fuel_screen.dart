// =============================================================================
// AZAMAN — DEMO FUEL: stations, pump choice and paying at the pump.
//
// Shown only in demo mode, in place of the honest "not open yet" Fuel page
// (which the real app keeps). A banner says the stations are demo ones. Every
// number comes from the demo server; unknown shows "—".
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/marketplace/portholes/vertical_entrance_hero.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/visual/az_tier.dart';

class DemoFuelScreen extends ConsumerStatefulWidget {
  const DemoFuelScreen({super.key, required this.isDark, required this.tier});
  final bool isDark;
  final AzTier tier;

  @override
  ConsumerState<DemoFuelScreen> createState() => _DemoFuelScreenState();
}

class _DemoFuelScreenState extends ConsumerState<DemoFuelScreen> {
  List<Map<String, dynamic>>? _stations;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final res = await ref.read(apiClientProvider).get('/demo/fuel/stations');
      final list = (jsonDecode(res.body)['stations'] as List)
          .cast<Map<String, dynamic>>();
      if (mounted) setState(() => _stations = list);
    } catch (_) {
      if (mounted) setState(() => _error = 'Stations could not be loaded.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final upper = widget.isDark ? const Color(0xFF0B0D12) : Colors.white;
    final ink = widget.isDark ? Colors.white : const Color(0xFF14171F);
    final lower = Color.lerp(PortholeVertical.fuel.color, Colors.black, .35)!;
    return Scaffold(
      key: const ValueKey('fuel-demo'),
      backgroundColor: lower,
      body: Column(
        children: [
          ColoredBox(
            color: upper,
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(HugeIconsStroke.arrowLeft01, color: ink),
                  ),
                  VerticalEntranceHero(
                    vertical: PortholeVertical.fuel,
                    isDark: widget.isDark,
                    tier: widget.tier,
                    ink: ink,
                    mutedInk: ink.withValues(alpha: .7),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: [
                Text(
                  'Demo stations. Fuel is not open on the real server yet.',
                  style: TextStyle(color: Colors.white.withValues(alpha: .75)),
                ),
                const SizedBox(height: 12),
                if (_error != null)
                  Text(_error!, style: const TextStyle(color: Colors.white))
                else if (_stations == null)
                  const Center(child: CircularProgressIndicator())
                else
                  for (final s in _stations!)
                    Card(
                      color: Colors.white.withValues(alpha: .1),
                      child: ListTile(
                        title: Text(
                          '${s['name']}',
                          style: const TextStyle(color: Colors.white),
                        ),
                        subtitle: Text(
                          '${s['area']} · ${s['pumps']} pumps · ${s['open']}\n'
                          'Petrol GH₵ ${(s['prices'] as Map)['PETROL'] ?? '—'} per litre',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .75),
                          ),
                        ),
                        isThreeLine: true,
                        onTap: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => _PumpSheet(station: s),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PumpSheet extends ConsumerStatefulWidget {
  const _PumpSheet({required this.station});
  final Map<String, dynamic> station;

  @override
  ConsumerState<_PumpSheet> createState() => _PumpSheetState();
}

class _PumpSheetState extends ConsumerState<_PumpSheet> {
  int _pump = 1;
  late String _fuel = (widget.station['prices'] as Map).keys.first as String;
  final _amount = TextEditingController(text: '100');
  bool _busy = false;
  String? _message;
  Map<String, dynamic>? _receipt;

  Future<void> _pay() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final res = await ref.read(apiClientProvider).post('/demo/fuel/pay', {
        'stationId': widget.station['id'],
        'pump': _pump,
        'fuel': _fuel,
        'amountGhs': _amount.text.trim(),
      });
      final r = jsonDecode(res.body)['receipt'] as Map<String, dynamic>;
      if (mounted) setState(() => _receipt = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not reach the station.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prices = (widget.station['prices'] as Map).cast<String, dynamic>();
    final r = _receipt;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.station['name']}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          if (r != null) ...[
            Text('Paid GH₵ ${r['amountGhs']}'),
            Text('${r['litres']} litres of ${r['fuel']} at pump ${r['pump']}'),
            Text('Reference ${r['reference']}'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ] else ...[
            Wrap(
              spacing: 8,
              children: [
                for (final k in prices.keys)
                  ChoiceChip(
                    label: Text('$k  GH₵ ${prices[k]}'),
                    selected: _fuel == k,
                    onSelected: (_) => setState(() => _fuel = k),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (var p = 1; p <= (widget.station['pumps'] as int); p++)
                  ChoiceChip(
                    label: Text('Pump $p'),
                    selected: _pump == p,
                    onSelected: (_) => setState(() => _pump = p),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount (GH₵)'),
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_message!),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _pay,
              child: Text(_busy ? 'Paying…' : 'Pay from wallet'),
            ),
          ],
        ],
      ),
    );
  }
}
