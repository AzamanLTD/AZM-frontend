/// The server publishes presentation separately from prices and inventory.
/// Unknown versions and invalid designs leave the existing shop usable.
class StorePresentation {
  static const templates = {
    "RETAIL": [
      "lookbook",
      "aisles",
      "drop",
      "catalogue",
      "spotlight",
      "boutique",
    ],
    "FOOD_BEVERAGE": [
      "dishbook",
      "counter",
      "tasting",
      "combos",
      "cafe",
      "market",
    ],
    "HOSPITALITY": ["tower", "villas", "retreat"],
    "LOGISTICS": ["departures", "route", "fleet"],
    "FUEL": ["station", "services", "finder"],
  };
  static const palettes = ['brand', 'ink', 'clay', 'forest', 'plum', 'ocean'];
  static const shapes = ['square', 'portrait', 'landscape'];
  static const _fields = {
    'version',
    'template',
    'palette',
    'heading',
    'selection',
    'media',
    'density',
    'showDescription',
  };
  static final _unsafe = RegExp(
    r'[\p{Cc}\p{Cs}\p{Zl}\p{Zp}\u202A-\u202E\u2066-\u2069]',
    unicode: true,
  );
  static final _id = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$');

  final String template, palette, heading, media, density;
  final bool showDescription;
  final List<String> selection;
  const StorePresentation._(
    this.template,
    this.palette,
    this.heading,
    this.media,
    this.density,
    this.showDescription,
    this.selection,
  );

  static StorePresentation? fromExperience(
    Object? experience,
    String? category,
  ) {
    if (experience is! Map) return null;
    final p = experience['presentation'];
    if (p is! Map ||
        p.length != _fields.length ||
        !_fields.every(p.containsKey) ||
        p['version'] != 1) {
      return null;
    }
    final ids = p['selection'], heading = p['heading'];
    if (!(templates[category]?.contains(p['template']) ?? false) ||
        !palettes.contains(p['palette']) ||
        !shapes.contains(p['media']) ||
        !const ['airy', 'compact'].contains(p['density']) ||
        p['showDescription'] is! bool ||
        heading is! String ||
        heading.length > 60 ||
        _unsafe.hasMatch(heading) ||
        ids is! List ||
        ids.length > 12 ||
        ids.any((x) => x is! String || !_id.hasMatch(x)) ||
        ids.toSet().length != ids.length) {
      return null;
    }
    return StorePresentation._(
      p['template'],
      p['palette'],
      heading,
      p['media'],
      p['density'],
      p['showDescription'],
      List<String>.unmodifiable(ids),
    );
  }

  /// Prioritise only records found in this store. Keep the rest discoverable.
  List<T> ordered<T extends Object>(Iterable<T> live, String Function(T) key) {
    final records = <String, T>{for (final item in live) key(item): item};
    return [
      for (final id in selection)
        if (records.remove(id) case final item?) item,
      ...records.values,
    ];
  }
}
