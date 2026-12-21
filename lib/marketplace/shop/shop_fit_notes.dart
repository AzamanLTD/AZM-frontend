import 'dart:convert';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/models/product_options.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';

import 'package:azaman/visual/az_tier.dart';
import 'package:hugeicons_pro/hugeicons.dart';

part 'shop_size_matches.dart';

String? measurementError(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return null;
  final value = double.tryParse(text.replaceAll(',', '.'));
  return RegExp(r'^\d{1,3}([.,]\d{1,2})?$').hasMatch(text) &&
          value != null &&
          value > 0
      ? null
      : 'Use a positive number in cm';
}

final _account = Provider<String?>(
  (ref) => ref.watch(
    authProvider.select(
      (state) => state.isAuthenticated ? state.user?.id : null,
    ),
  ),
);

/// Web previews and demo accounts never retain measurements on disk.
final _session = StateProvider<Map<String, String>>((ref) {
  ref.watch(_account);
  return const {};
});

const _pointNames = {
  'chest': 'Bust or chest',
  'waist': 'Waist',
  'hips': 'Hips',
  'inseam': 'Inside leg',
  'shoulder': 'Shoulder breadth',
  'arm': 'Arm length',
  'upperArm': 'Upper arm',
  'thigh': 'Thigh',
  'length': 'Longer foot',
  'width': 'Foot width',
};

String compareBodySize(BodySizeRange chart, Map<String, int> measures) {
  final missing = <String>[], outside = <String>[];
  for (final range in chart.mm.entries) {
    final name = _pointNames[range.key]!;
    final value = measures[name];
    if (value == null) {
      missing.add(name);
    } else if (value < range.value.$1 || value > range.value.$2) {
      outside.add(name);
    }
  }
  if (outside.isNotEmpty) return 'Outside range for ${outside.join(', ')}';
  if (missing.isNotEmpty) return 'Still needed \u00b7 ${missing.join(', ')}';
  return 'Within this store\u2019s range';
}

enum FitCategory {
  shirts('Shirts', [
    'Bust or chest',
    'Waist',
    'Shoulder breadth',
    'Arm length',
    'Upper arm',
  ]),
  trousers('Trousers', ['Waist', 'Hips', 'Inside leg', 'Thigh']),
  shoes('Shoes', ['Left foot', 'Right foot', 'Foot width']),
  dresses('Dresses', [
    'Bust or chest',
    'Waist',
    'Hips',
    'Shoulder breadth',
    'Arm length',
    'Upper arm',
  ]);

  const FitCategory(this.label, this.points);
  final String label;
  final List<String> points;
}

FitCategory? fitCategoryFor(String? category) {
  final name = category?.trim().toLowerCase();
  return switch (name) {
    'shoes' ||
    'footwear' ||
    'trainers' ||
    'sneakers' ||
    'boots' => FitCategory.shoes,
    'shirts' || 'tops' || 't-shirts' || 'shirt' => FitCategory.shirts,
    'trousers' || 'jeans' || 'pants' || 'shorts' => FitCategory.trousers,
    'dress' || 'dresses' => FitCategory.dresses,
    _ => null,
  };
}

const _guides = {
  'Bust or chest':
      'Wrap the tape around the fullest part of your chest. Keep it level across your back.',
  'Waist':
      'Measure around your natural waist, just above your hips. Keep the tape comfortably loose.',
  'Hips':
      'Stand with your feet together. Measure around the widest part of your hips.',
  'Inside leg':
      'Measure down the inside of your leg from the crotch to your ankle.',
  'Shoulder breadth':
      'Ask someone to measure across your back, from one shoulder point to the other.',
  'Arm length':
      'Bend your elbow. Ask someone to measure from your shoulder point, over the elbow, to your wrist.',
  'Upper arm':
      'Relax your arm. Wrap the tape around the fullest part above your elbow.',
  'Thigh':
      'Stand with your weight even. Wrap the tape around the fullest part of your thigh.',
  'Left foot':
      'Stand with your left heel against a wall. Measure from the wall to your longest toe.',
  'Right foot':
      'Repeat on your right foot. Compare the longer foot with the store\u2019s chart.',
  'Foot width': 'Measure across the widest part of your foot while standing.',
};

Future<void> showShopFitNotes(
  BuildContext context, {
  FitCategory? category,
  List<ProductOption> sizes = const [],
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _FitPage(initial: category, sizes: sizes),
  ),
);

class _FitPage extends ConsumerStatefulWidget {
  const _FitPage({this.initial, required this.sizes});
  final List<ProductOption> sizes;
  final FitCategory? initial;
  @override
  ConsumerState<_FitPage> createState() => _FitState();
}

class _FitState extends ConsumerState<_FitPage> {
  late FitCategory _category = widget.initial ?? FitCategory.shirts;
  int _index = 0;
  String get _point => _category.points[_index];
  bool _inches = false;
  String get _unit => _inches ? 'in' : 'cm';
  double get _scale => _inches ? 25.4 : 10;
  final _mm = <String, int>{};
  String _legacyStyle = '';
  bool _discovery = false;
  String? _fit;
  final _input = TextEditingController();
  String? _invalid;

  void _sync() {
    _invalid = null;
    final value = _mm[_point];
    _input.text = value == null
        ? ''
        : (value / _scale).toStringAsFixed(_inches ? 2 : 1);
  }

  void _changePoint(FitCategory category, int index) {
    if (_invalid != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _category = category;
      _index = index;
      _sync();
    });
  }

  void _set(int? mm) => setState(() {
    if (mm == null) {
      _mm.remove(_point);
    } else {
      _mm[_point] = mm;
    }
    _sync();
  });

  void _typed(String raw) {
    final text = raw.trim();
    final value = double.tryParse(text.replaceAll(',', '.'));
    final mm = value == null || !value.isFinite || value > 999
        ? 0
        : (value * _scale).round();
    setState(() {
      _invalid = null;
      if (text.isEmpty) {
        _mm.remove(_point);
      } else if (measurementError(text) != null || mm < 1 || mm > 9999) {
        _invalid = 'Enter a positive measurement in $_unit';
      } else {
        _mm[_point] = mm;
      }
    });
  }

  final _storage = const FlutterSecureStorage();
  late final String? _owner;
  late final bool _local;
  String get _key => 'shop_fit_v1_$_owner';
  bool _busy = true, _loaded = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _owner = ref.read(_account);
    _local = !kIsWeb && !AppConfig.demoMode && (_owner?.isNotEmpty ?? false);
    _load();
  }

  Future<void> _load() async {
    try {
      final values = _local
          ? jsonDecode(await _storage.read(key: _key) ?? '{}') as Map
          : ref.read(_session);
      if (!mounted || ref.read(_account) != _owner) return;
      for (final point in _guides.keys) {
        final v = values[point]?.toString().replaceAll(',', '.');
        if (v == null) continue;
        final mm = values['unit'] == 'mm'
            ? int.tryParse(v)
            : ((double.tryParse(v) ?? 0) * 10).round();
        if (mm != null && mm > 0) _mm[point] = mm;
      }
      _discovery = values['discovery'] == 'yes';
      _legacyStyle = values['Fit and style'] as String? ?? '';
      _fit = values['preference'] as String?;
      _inches = values['display'] == 'in';
      _sync();
      _loaded = true;
      _error = null;
    } catch (_) {
      _error = 'Could not open your sizes. Try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save({bool clear = false}) async {
    if (_busy ||
        !_loaded ||
        ref.read(_account) != _owner ||
        (!clear && _invalid != null)) {
      return;
    }
    final values = <String, String>{
      if (!clear) ...{
        'unit': 'mm',
        'display': _unit,
        if (_discovery) 'discovery': 'yes',
        if (_fit != null) 'preference': _fit!,
        if (_legacyStyle.isNotEmpty) 'Fit and style': _legacyStyle,
        for (final e in _mm.entries) e.key: e.value.toString(),
      },
    };
    setState(() => _busy = true);
    try {
      if (!_local) {
        ref.read(_session.notifier).state = values;
      } else if (clear) {
        await _storage.delete(key: _key);
      } else {
        await _storage.write(key: _key, value: jsonEncode(values));
      }
      if (mounted && ref.read(_account) == _owner) {
        ref.invalidate(_savedFit);
        ref.invalidate(_visitedStock);
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save changes. Please try again.';
        });
      }
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final accent = theme.colorScheme.primary;
    final current = _mm[_point];
    final (lo, hi) = switch (_point) {
      'Foot width' => (30, 180),
      'Left foot' || 'Right foot' => (80, 400),
      'Inside leg' => (250, 1250),
      'Shoulder breadth' => (200, 700),
      'Arm length' => (150, 1000),
      'Upper arm' => (100, 700),
      'Thigh' => (200, 1100),
      _ => (300, 2200),
    };
    final low = current != null && current < lo ? current : lo;
    final high = current != null && current > hi ? current : hi;
    final changed = ref.watch(_account) != _owner;
    final longest = _mm['Left foot'] != null && _mm['Right foot'] != null
        ? (_mm['Left foot']! > _mm['Right foot']!
              ? _mm['Left foot']!
              : _mm['Right foot']!)
        : null;
    return Scaffold(
      appBar: AppBar(title: const Text('My sizes')),
      body: SafeArea(
        child: changed
            ? const Center(child: Text('Account changed. Reopen your sizes.'))
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    if (_error != null) Text(_error!),
                    if (!_loaded && !_busy)
                      TextButton(onPressed: _load, child: const Text('Retry')),
                    if (_loaded) ...[
                      Text(
                        'What are you shopping for?',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LayoutBuilder(
                        builder: (context, box) => Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final c in FitCategory.values)
                              SizedBox(
                                width: (box.maxWidth - 8) / 2,
                                child: Semantics(
                                  selected: c == _category,
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(48, 48),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      side: BorderSide(
                                        color: c == _category
                                            ? accent
                                            : theme.dividerColor,
                                      ),
                                      foregroundColor: c == _category
                                          ? theme.colorScheme.onPrimary
                                          : ink,
                                      backgroundColor: c == _category
                                          ? accent
                                          : Colors.transparent,
                                    ),
                                    onPressed: () => _changePoint(c, 0),
                                    child: Text(c.label),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: ink.withValues(alpha: .05),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              Wrap(
                                spacing: 8,
                                children: [
                                  for (final (i, name)
                                      in _category.points.indexed)
                                    ChoiceChip(
                                      label: Text(name),
                                      showCheckmark: false,
                                      selected: i == _index,
                                      onSelected: (_) =>
                                          _changePoint(_category, i),
                                    ),
                                ],
                              ),
                              ExcludeSemantics(
                                child: AnimatedSwitcher(
                                  duration:
                                      MediaQuery.disableAnimationsOf(context) ||
                                          azTierOf(context, ref) == AzTier.still
                                      ? Duration.zero
                                      : const Duration(milliseconds: 180),
                                  child: CustomPaint(
                                    key: ValueKey((_category, _point)),
                                    size: const Size(244, 140),
                                    painter: _GuidePainter(
                                      _category,
                                      _point,
                                      ink,
                                      accent,
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                _guides[_point]!,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const Key('measure-value'),
                                      controller: _input,
                                      onChanged: _typed,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      decoration: InputDecoration(
                                        labelText: _point,
                                        hintText: '\u2014',
                                        suffixText: _unit,
                                        errorText: _invalid,
                                        errorMaxLines: 2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  for (final unit in ['cm', 'in'])
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(48, 48),
                                        backgroundColor: unit == _unit
                                            ? accent.withValues(alpha: .16)
                                            : null,
                                      ),
                                      onPressed: () => setState(() {
                                        if (_invalid == null) {
                                          _inches = unit == 'in';
                                          _sync();
                                        }
                                      }),
                                      child: Text(
                                        unit == 'in' ? 'Inches' : 'cm',
                                      ),
                                    ),
                                ],
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    tooltip: 'Decrease',
                                    onPressed: current == null || current <= 1
                                        ? null
                                        : () => _set(current - 1),
                                    icon: const Icon(HugeIconsStroke.minusSign),
                                  ),
                                  Expanded(
                                    child: Slider(
                                      min: low.toDouble(),
                                      max: high.toDouble(),
                                      value: (current ?? low).toDouble(),
                                      semanticFormatterCallback: (v) =>
                                          current == null
                                          ? 'Not set'
                                          : '${(v / _scale).toStringAsFixed(2)} $_unit',
                                      onChanged: (v) => _set(v.round()),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Increase',
                                    onPressed:
                                        current == null || current >= 9999
                                        ? null
                                        : () => _set(current + 1),
                                    icon: const Icon(HugeIconsStroke.plusSign),
                                  ),
                                ],
                              ),
                              TextButton(
                                onPressed: () => _set(null),
                                child: Text(
                                  current == null
                                      ? 'Slide or type a value in $_unit'
                                      : 'Clear this measurement',
                                ),
                              ),
                              if (_category == FitCategory.shoes &&
                                  longest != null)
                                Text(
                                  'Longer foot: ${(longest / _scale).toStringAsFixed(2)} $_unit',
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (_category != FitCategory.shoes) ...[
                        const SizedBox(height: 14),
                        const Text('Preferred fit'),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final fit in ['Close', 'Regular', 'Loose'])
                              ChoiceChip(
                                label: Text(fit),
                                selected: fit == _fit,
                                onSelected: (on) =>
                                    setState(() => _fit = on ? fit : null),
                              ),
                          ],
                        ),
                      ],
                      if (_legacyStyle.isNotEmpty) Text(_legacyStyle),
                      const SizedBox(height: 12),
                      Text(
                        _local
                            ? 'Private on this device. Stores never receive these measurements.'
                            : 'For this session only. Stores never receive these measurements.',
                      ),
                      if (widget.initial == _category &&
                          widget.sizes.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'This store\u2019s size guide',
                          style: theme.textTheme.titleMedium,
                        ),
                        for (final size in widget.sizes)
                          if (size.bodySize case final chart?
                              when chart.kind == _category.name)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                '${size.name} \u00b7 ${compareBodySize(chart, {..._mm, if (longest != null) "Longer foot": longest})}',
                              ),
                              subtitle: Text(
                                chart.mm.entries
                                    .map(
                                      (e) =>
                                          '${_pointNames[e.key]} ${(e.value.$1 / _scale).toStringAsFixed(_inches ? 2 : 1)}\u2013${(e.value.$2 / _scale).toStringAsFixed(_inches ? 2 : 1)} $_unit',
                                    )
                                    .join('   '),
                              ),
                            ),
                        const Text(
                          'Based on body measurements. Check stock and choose your own size on the product page.',
                        ),
                      ] else if (widget.initial == _category)
                        const Text(
                          'No size chart is available here. Ask the shop before choosing a size.',
                        ),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: _discovery,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() => _discovery = v),
                        title: const Text('Show matches in shops'),
                        subtitle: const Text(
                          'Compare saved measurements on this device. See newly spotted items and restocks when you revisit a shop in this session. Check size availability with the shop.',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 52),
                        ),
                        onPressed: _busy || _invalid != null
                            ? null
                            : () => _save(),
                        child: const Text('Save sizes'),
                      ),
                      TextButton(
                        onPressed: _busy ? null : () => _save(clear: true),
                        child: const Text('Clear all sizes'),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}

class _GuidePainter extends CustomPainter {
  const _GuidePainter(this.category, this.point, this.ink, this.accent);
  final FitCategory category;
  final String point;
  final Color ink, accent;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 244, size.height / 140);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..color = ink.withValues(alpha: .72);
    final p = Path();
    if (category == FitCategory.shoes) {
      p.moveTo(30, 46);
      p.quadraticBezierTo(64, 65, 84, 25);
      p.lineTo(126, 64);
      p.quadraticBezierTo(143, 75, 192, 79);
      p.quadraticBezierTo(218, 79, 218, 104);
      p.lineTo(26, 104);
      p.close();
      p.moveTo(27, 94);
      p.lineTo(216, 94);
      for (int i = 0; i < 4; i++) {
        p.moveTo(86.0 + i * 10, 38.0 + i * 9);
        p.relativeLineTo(-12, 9);
      }
      if (point == 'Foot width') {
        p.reset();
        p.addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(88, 8, 68, 124),
            const Radius.circular(32),
          ),
        );
        p.addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(98, 65, 48, 56),
            const Radius.circular(21),
          ),
        );
      }
    } else if (category == FitCategory.trousers) {
      p.moveTo(80, 12);
      p.lineTo(164, 12);
      p.lineTo(177, 125);
      p.lineTo(137, 125);
      p.lineTo(122, 56);
      p.lineTo(107, 125);
      p.lineTo(67, 125);
      p.close();
      p.moveTo(79, 24);
      p.lineTo(165, 24);
    } else {
      p.moveTo(100, 12);
      p.quadraticBezierTo(122, 44, 144, 12);
      p.lineTo(183, 27);
      p.lineTo(200, 62);
      p.lineTo(169, 76);
      p.lineTo(160, 53);
      p.lineTo(160, 86);
      final flare = category == FitCategory.dresses ? 22.0 : 0.0;
      p.lineTo(160 + flare, 126);
      p.lineTo(84 - flare, 126);
      p.lineTo(84, 53);
      p.lineTo(75, 76);
      p.lineTo(44, 62);
      p.lineTo(61, 27);
      p.close();
    }
    canvas.drawPath(p, Paint()..color = ink.withValues(alpha: .055));
    canvas.drawPath(p, line);
    if (point == 'Arm length') {
      // Shoulder point, bent elbow, wrist: the tape follows the arm.
      const stops = [Offset(183, 27), Offset(220, 68), Offset(202, 114)];
      final arm = Path()..addPolygon(stops, false);
      canvas.drawPath(
        arm,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 20
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = ink.withValues(alpha: .12),
      );
      canvas.drawPath(
        arm,
        line
          ..color = accent
          ..strokeWidth = 4,
      );
      for (final o in stops) {
        canvas.drawCircle(o, 5, Paint()..color = accent);
      }
      return;
    }
    final (a, b) = switch (point) {
      'Left foot' ||
      'Right foot' => (const Offset(26, 116), const Offset(218, 116)),
      'Foot width' => (const Offset(83, 44), const Offset(161, 44)),
      'Inside leg' => (const Offset(122, 56), const Offset(107, 125)),
      'Shoulder breadth' => (const Offset(61, 27), const Offset(183, 27)),
      'Upper arm' => (const Offset(191, 45), const Offset(164, 64)),
      'Thigh' => (const Offset(124, 66), const Offset(170, 66)),
      'Hips' when category == FitCategory.trousers => (
        const Offset(72, 42),
        const Offset(172, 42),
      ),
      'Hips' => (const Offset(69, 108), const Offset(175, 108)),
      'Waist' when category == FitCategory.trousers => (
        const Offset(76, 18),
        const Offset(168, 18),
      ),
      'Waist' => (const Offset(80, 86), const Offset(164, 86)),
      _ => (const Offset(78, 56), const Offset(166, 56)),
    };
    canvas.drawLine(
      a,
      b,
      line
        ..color = accent
        ..strokeWidth = 4,
    );
    for (final o in [a, b]) {
      canvas.drawCircle(o, 5, Paint()..color = accent);
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) =>
      category != old.category ||
      point != old.point ||
      ink != old.ink ||
      accent != old.accent;
}
