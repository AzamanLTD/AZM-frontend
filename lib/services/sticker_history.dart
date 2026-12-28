import 'package:shared_preferences/shared_preferences.dart';

/// Device-local picker history. Never persist anonymous selections or load
/// artwork that has since been retired from the catalogue.
class StickerHistory {
  StickerHistory(this.member, this.allowed);
  final String? member;
  final Set<String> allowed;
  final recent = <String>[];
  final favourites = <String>[];
  static const recentLimit = 16;

  Future<void> load() async {
    if (member == null || member!.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in {
        'recent': recent,
        'favourites': favourites,
      }.entries) {
        // Corruption in one list must not erase the other on its next edit.
        final stored = prefs.get('chat.stickers.$member.${entry.key}');
        if (stored is! List) continue;
        final merged = <String>{
          ...entry.value,
          ...stored.whereType<String>().where(allowed.contains),
        };
        entry.value
          ..clear()
          ..addAll(
            merged.take(entry.key == 'recent' ? recentLimit : allowed.length),
          );
      }
    } catch (_) {
      // A preferences error must not prevent sending from the bundled packs.
    }
  }

  Future<void> remember(String path) async {
    if (!allowed.contains(path)) return;
    recent.remove(path);
    recent.insert(0, path);
    if (recent.length > recentLimit) recent.removeLast();
    await _save('recent', recent);
  }

  Future<void> toggle(String path) async {
    if (!allowed.contains(path)) return;
    if (!favourites.remove(path)) favourites.insert(0, path);
    await _save('favourites', favourites);
  }

  Future<void> _save(String list, List<String> paths) async {
    if (member == null || member!.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('chat.stickers.$member.$list', List.of(paths));
    } catch (_) {
      // Keep this session usable when storage is unavailable.
    }
  }
}
