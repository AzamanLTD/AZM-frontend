import 'package:flutter/material.dart';
import '../../models/product_options.dart';

const _points = {
  'shirts': ['chest', 'waist', 'shoulder', 'arm', 'upperArm'],
  'trousers': ['waist', 'hips', 'inseam', 'thigh'],
  'dresses': ['chest', 'waist', 'hips', 'shoulder', 'arm', 'upperArm'],
  'shoes': ['length', 'width'],
};
const _names = {
  'chest': 'Bust or chest',
  'waist': 'Waist',
  'shoulder': 'Shoulder breadth',
  'arm': 'Arm length',
  'upperArm': 'Upper arm',
  'hips': 'Hips',
  'inseam': 'Inside leg',
  'thigh': 'Thigh',
  'length': 'Longer foot length',
  'width': 'Foot width',
};

Map<String, dynamic>? chartFor(String kind, Map<String, String> fields) {
  if (kind.isEmpty) return null;
  final mm = <String, List<int>>{};
  for (final point in _points[kind] ?? const <String>[]) {
    final pair = [
      for (final edge in ['min', 'max']) (fields['$point.$edge'] ?? '').trim(),
    ];
    if (pair.every((v) => v.isEmpty)) continue;
    if (!pair.every((v) => RegExp(r'^\d{1,3}(\.\d)?$').hasMatch(v))) {
      throw FormatException(
        'Enter both limits for ${_names[point]} in cm, with up to one decimal place.',
      );
    }
    final bounds = pair.map((v) => (double.parse(v) * 10).round()).toList();
    if (bounds.first < 1 || bounds.first > bounds.last) {
      throw FormatException('Check the range for ${_names[point]}.');
    }
    mm[point] = bounds;
  }
  if (mm.isEmpty) {
    throw const FormatException('Add a measurement range or choose No guide.');
  }
  return {'kind': kind, 'mm': mm};
}

class SizeGuide extends StatefulWidget {
  const SizeGuide({
    super.key,
    required this.name,
    required this.initial,
    required this.otherKinds,
  });
  final String name;
  final Map<String, dynamic>? initial;
  final Set<String> otherKinds;
  @override
  State<SizeGuide> createState() => _SizeGuideState();
}

class _SizeGuideState extends State<SizeGuide> {
  String kind = '';
  String? error;
  Map<String, String> fields = {};
  int revision = 0;
  @override
  void initState() {
    super.initState();
    final chart = BodySizeRange.parse(widget.initial);
    kind = chart?.kind ?? widget.otherKinds.firstOrNull ?? '';
    if (chart != null) {
      for (final e in chart.mm.entries) {
        fields['${e.key}.min'] = (e.value.$1 / 10).toString();
        fields['${e.key}.max'] = (e.value.$2 / 10).toString();
      }
    }
  }

  void submit() {
    try {
      if (kind.isNotEmpty && widget.otherKinds.any((k) => k != kind)) {
        throw const FormatException(
          'Use one category for all sizes on this product.',
        );
      }
      Navigator.of(context).pop((chart: chartFor(kind, fields)));
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.name;
    Map<String, dynamic>? chart;
    try {
      chart = chartFor(kind, fields);
    } on FormatException catch (_) {}
    final preview = BodySizeRange.parse(chart);
    return Scaffold(
      appBar: AppBar(title: const Text('Body size guide')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(name, style: Theme.of(context).textTheme.headlineSmall),
            const Text(
              'Choose a sizing category. Select No guide to remove the chart for this size.',
            ),
            DropdownButton<String>(
              isExpanded: true,
              value: kind,
              items: [
                for (final id in ['', ..._points.keys])
                  DropdownMenuItem(
                    value: id,
                    child: Text(
                      id.isEmpty
                          ? 'No guide'
                          : '${id[0].toUpperCase()}${id.substring(1)}',
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null && v != kind) {
                  setState(() {
                    kind = v;
                    revision++;
                    fields = {};
                    error = null;
                  });
                }
              },
            ),
            if (kind.isNotEmpty) ...[
              const Text(
                'Use customer measurements in centimetres. Leave both limits blank to skip a measurement.',
              ),
              for (final point in _points[kind]!) ...[
                const SizedBox(height: 14),
                Text(_names[point]!),
                Row(
                  children: [
                    for (final end in ['min', 'max'])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: TextFormField(
                            key: ValueKey((revision, point, end)),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            initialValue: fields['$point.$end'],
                            decoration: InputDecoration(
                              labelText: end == 'min' ? 'From (cm)' : 'To (cm)',
                            ),
                            onChanged: (v) => setState(() {
                              fields['$point.$end'] = v;
                              error = null;
                            }),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
            if (preview != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Example match · ${name.trim()}\n${preview.mm.entries.map((e) => "${_names[e.key]} ${((e.value.$1 + e.value.$2) ~/ 2) / 10} cm").join(" · ")}\nAll listed measurements must fit. Stock is checked separately.',
                  ),
                ),
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: submit,
                child: const Text('Apply to size'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
