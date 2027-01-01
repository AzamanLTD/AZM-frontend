/// Versioned Studio input. Availability is never granted by this document.
class StoreWelcome {
  const StoreWelcome._(this.template, this.palette, this.motion, this.logoLeft);
  // A published style customizes the entrance. Its absence never disables it.
  static const standard = StoreWelcome._('signature', 'brand', 'settle', false);

  final String template;
  final String palette;
  final String motion;
  final bool logoLeft;

  static StoreWelcome? fromExperience(Object? data) {
    if (data is! Map ||
        (data.containsKey('schemaVersion') && data['schemaVersion'] != 1)) {
      return null;
    }
    final raw = data['welcome'];
    if (raw is! Map ||
        raw.length != 4 ||
        raw['version'] != 1 ||
        !const {'signature', 'curtain'}.contains(raw['template']) ||
        !const {'brand', 'logo'}.contains(raw['palette']) ||
        !const {'settle', 'reveal'}.contains(raw['motion'])) {
      return null;
    }
    return StoreWelcome._(
      raw['template'] as String,
      raw['palette'] as String,
      raw['motion'] as String,
      data['welcomePlacement'] == 'left',
    );
  }
}
