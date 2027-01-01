import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:azaman/providers/auth_provider.dart';

final hideArchiveProvider = StateNotifierProvider<ArchiveVisibility, bool?>((
  ref,
) {
  final id = ref.watch(authProvider.select((a) => a.user?.id));
  return ArchiveVisibility(id?.toString());
});

class ArchiveVisibility extends StateNotifier<bool?> {
  ArchiveVisibility(this.owner) : super(null) {
    _load();
  }
  final String? owner;
  String get _key => 'inbox.hideArchive.v1.$owner';
  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) state = owner != null && (prefs.getBool(_key) ?? false);
    } catch (_) {
      if (mounted) state = false;
    }
  }

  Future<void> set(bool hidden) async {
    if (owner == null || state == null) return;
    final previous = state;
    state = null;
    try {
      final saved = await (await SharedPreferences.getInstance()).setBool(
        _key,
        hidden,
      );
      if (mounted) state = saved ? hidden : previous;
    } catch (_) {
      if (mounted) state = previous;
    }
  }
}
