import 'package:flutter/services.dart';

/// Only allow broad categories in the user-editable mail draft. Never pass a
/// platform response, raw error, stack trace or device identifier through.
const _categories = {
  'memory': 'low memory',
  'unresponsive': 'app stopped responding',
  'crash': 'app crash',
  'native_crash': 'native crash',
  'user_requested': 'user requested stop',
  'self': 'app exited',
  'signal': 'process ended by a signal',
};

Future<String> problemReportBody({
  required String? version,
  required TargetPlatform platform,
  required bool web,
}) async {
  final name = web
      ? 'Web'
      : switch (platform) {
          TargetPlatform.android => 'Android',
          TargetPlatform.iOS => 'iPhone',
          _ => platform.name,
        };
  final message =
      'What happened:\n\n\n'
      'Azaman ${version ?? '(version not known)'} on $name';
  if (web || platform != TargetPlatform.android) return message;
  try {
    final code = await const MethodChannel('azaman/phone')
        .invokeMethod<String>('previousExitCategory')
        .timeout(const Duration(milliseconds: 700), onTimeout: () => null);
    final reason = _categories[code];
    if (reason != null) {
      return '$message\nPrevious app exit reported by Android in the last day: $reason. '
          'This may be unrelated to the problem.';
    }
  } catch (_) {
    // Support must remain reachable on older builds and unavailable channels.
  }
  return message;
}
