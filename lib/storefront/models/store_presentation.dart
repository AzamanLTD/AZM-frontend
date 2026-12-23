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
    "FUEL": ["station", "services", "finder", "pump_board", "pump_ticket"],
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
  final StoreStyling? styling;
  final StoreComponents? components;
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
    this.styling,
    this.components,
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
      StoreStyling.read(experience['styling'], p['template']),
      StoreComponents.read(experience['components'], category),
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

/// An optional sibling so a newer detail style never invalidates the layout.
class StoreStyling {
  final String price, heading, label, photo;
  const StoreStyling._(this.price, this.heading, this.label, this.photo);

  static StoreStyling? read(Object? raw, String template) {
    if (raw is! Map || raw.length != 5 || raw['version'] != 1) return null;
    final price = raw['price'],
        heading = raw['heading'],
        label = raw['label'],
        photo = raw['photo'];
    if (!const ['editorial', 'clean', 'bold'].contains(heading) ||
        !const ['plain', 'category', 'numbered'].contains(label) ||
        !const ['original', 'soft', 'whole', 'hidden'].contains(photo) ||
        !const ['aligned', 'below', 'tag', 'overlay'].contains(price)) {
      return null;
    }
    if (photo == 'whole' &&
        !StorePresentation.templates['RETAIL']!.contains(template)) {
      return null;
    }
    if (photo != 'original' &&
        const [
          'tasting',
          'departures',
          'route',
          'station',
          'services',
          'finder',
          'pump_board',
          'pump_ticket',
        ].contains(template)) {
      return null;
    }
    if ((price == 'tag' || price == 'overlay') &&
        (photo == 'hidden' ||
            photo == 'whole' ||
            !const [
              'lookbook',
              'drop',
              'spotlight',
              'boutique',
              'dishbook',
              'cafe',
            ].contains(template))) {
      return null;
    }
    return StoreStyling._(price, heading, label, photo);
  }
}

/// Optional component overrides. A malformed choice never disables a valid
/// published template or changes inventory, ordering or permissions.
class StoreComponents {
  static const choices = {
    'header': ['compact', 'centered', 'split'],
    'banner': ['none', 'panorama', 'poster', 'collage'],
    'edge': ['straight', 'round', 'wave'],
    'body': ['paper', 'cream', 'midnight'],
    'type': ['modern', 'editorial', 'bold'],
    'categories': ['chips', 'photos', 'tiles'],
    'icons': ['outline', 'solid', 'colour'],
    'cards': ['rows', 'grid', 'shelf'],
    'action': ['circle', 'pill', 'bar'],
  };
  final Map<String, String> _values;
  const StoreComponents._(this._values);
  String operator [](String key) => _values[key]!;
  static StoreComponents? read(Object? raw, String? category) {
    if ((category != 'RETAIL' && category != 'FOOD_BEVERAGE') ||
        raw is! Map ||
        raw['version'] != 1 ||
        raw.length != choices.length + 1) {
      return null;
    }
    for (final entry in choices.entries) {
      if (!entry.value.contains(raw[entry.key])) return null;
    }
    return StoreComponents._({
      for (final key in choices.keys) key: raw[key] as String,
    });
  }
}
