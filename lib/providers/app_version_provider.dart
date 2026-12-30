import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Only phone builds stamped by the build workflow include a revision.
/// Never change the package version used by the minimum-version gate.
String? installedVersion(
  String version, {
  String revision = const String.fromEnvironment('AZAMAN_BUILD_COMMIT'),
}) {
  final label = version.trim();
  if (label.isEmpty) return null;
  if (!RegExp(r'^[a-f0-9]{40}$').hasMatch(revision)) return label;
  return '$label · ${revision.substring(0, 8)}';
}

/// The version of the installed app, read from the app itself. Null when it
/// cannot be read, and then shown as "—".
final appVersionProvider = FutureProvider<String?>((ref) async {
  try {
    return installedVersion((await PackageInfo.fromPlatform()).version);
  } catch (_) {
    return null;
  }
});
