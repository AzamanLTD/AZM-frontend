/// A published collection may recommend products outside the default page.
/// Keep page order and let the original row win during a rolling upgrade.
List<Map<String, dynamic>> collectionProducts(Map<String, dynamic> data) {
  final seen = <String>{};
  final result = <Map<String, dynamic>>[];
  for (final key in ['products', 'collectionProducts']) {
    final rows = data[key];
    if (rows is! List) continue;
    for (final row in rows.whereType<Map>()) {
      final id = row['id'];
      if (id is! String || id.isEmpty || !seen.add(id)) continue;
      result.add(Map<String, dynamic>.from(row));
    }
  }
  return result;
}
