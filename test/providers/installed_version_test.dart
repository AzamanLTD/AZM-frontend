import 'package:azaman/providers/app_version_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Settings identifies phone builds without changing the installed version',
    () {
      const commit = '1234567890abcdef1234567890abcdef12345678';
      expect(installedVersion(' 1.0.0 ', revision: commit), '1.0.0 · 12345678');
      expect(installedVersion(' ', revision: commit), isNull);
      for (final revision in [
        '',
        'unexpected',
        'release/1.0',
        '12345678',
        'x' * 40,
      ]) {
        expect(installedVersion('1.0.0', revision: revision), '1.0.0');
      }
    },
  );
}
