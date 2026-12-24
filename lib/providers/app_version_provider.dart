import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The version of the installed app, read from the app itself. Null when it
/// cannot be read, and then shown as "—".
final appVersionProvider = FutureProvider<String?>((ref) async {
  try {
    final version = (await PackageInfo.fromPlatform()).version.trim();
    return version.isEmpty ? null : version;
  } catch (_) {
    return null;
  }
});
