import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/demo/demo_catalog.dart';
import 'package:azaman/demo/demo_catalog_pushed.dart';
import 'package:azaman/router/app_router.dart';

/// Every full path template the router serves, children joined to parents.
Set<String> _routerPatterns(List<RouteBase> routes, [String parent = '']) {
  final out = <String>{};
  for (final r in routes) {
    if (r is! GoRoute) continue;
    final full = r.path.startsWith('/')
        ? r.path
        : (parent == '/' ? '/${r.path}' : '$parent/${r.path}');
    final hasScreen = r.builder != null || r.pageBuilder != null;
    if (hasScreen) out.add(full);
    out.addAll(_routerPatterns(r.routes, full));
  }
  return out;
}

bool _matches(String pattern, String location) {
  final a = pattern.split('/');
  final b = Uri.parse(location).path.split('/');
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].startsWith(':')) {
      if (b[i].isEmpty) return false;
    } else if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

void main() {
  final router = createAppRouter();
  final patterns = _routerPatterns(router.configuration.routes);

  test('every routed screen has a demo catalog entry', () {
    final covered = demoCatalog
        .map((s) => s.pattern)
        .whereType<String>()
        .toSet();
    final missing = patterns.difference(covered).toList()..sort();
    expect(missing, isEmpty, reason: 'Routes with no demo way in: $missing');
  });

  test('every catalog pattern is a real route', () {
    final unknown = demoCatalog
        .map((s) => s.pattern)
        .whereType<String>()
        .where((p) => !patterns.contains(p))
        .toSet();
    expect(
      unknown,
      isEmpty,
      reason: 'Catalog patterns not in router: $unknown',
    );
  });

  test('every catalog location matches its pattern and resolves', () {
    for (final s in demoCatalog) {
      final loc = s.location;
      if (loc == null || s.pattern == null) continue;
      expect(_matches(s.pattern!, loc), isTrue, reason: '${s.id}: $loc');
      final match = router.configuration.findMatch(Uri.parse(loc));
      expect(match.matches, isNotEmpty, reason: '${s.id}: $loc');
      expect(match.error, isNull, reason: '${s.id}: $loc');
    }
  });

  test('catalog ids are unique and groups are known', () {
    final ids = demoCatalog.map((s) => s.id).toList();
    expect(ids.toSet().length, ids.length);
    for (final s in demoCatalog) {
      expect(DemoGroups.order, contains(s.group), reason: s.id);
    }
  });

  test('every screen file has a demo way in or a stated reason', () {
    final covered = <String>{
      for (final s in demoCatalog) ...s.files,
      ...demoPushedNotListed.keys,
    };
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.path.replaceAll('\\', '/').split('/').last)
        .where((n) => n.endsWith('_screen.dart'))
        .toSet();
    final missing = files.difference(covered).toList()..sort();
    expect(
      missing,
      isEmpty,
      reason: 'Screen files with no demo way in: $missing',
    );
  });

  test('pushed screens each have a builder and files', () {
    for (final s in demoPushedCatalog) {
      expect(s.builder, isNotNull, reason: s.id);
      expect(s.files, isNotEmpty, reason: s.id);
    }
  });
}
