import 'dart:io';

import 'package:azaman/config.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Google map opened without a key closes the app on both platforms.
void main() {
  test('a build without a key says maps are off', () {
    expect(AppConfig.mapsConfigured, isFalse);
  });

  test('every screen that opens a Google map checks for the key first', () {
    final users = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .map((f) => (path: f.path, source: f.readAsStringSync()))
        .where((f) => RegExp(r'\bGoogleMap\(').hasMatch(f.source))
        .toList();
    expect(users, isNotEmpty);
    for (final file in users) {
      final check = file.source.indexOf('AppConfig.mapsConfigured');
      expect(check, isNonNegative, reason: file.path);
      expect(
        check,
        lessThan(file.source.indexOf(RegExp(r'\bGoogleMap\('))),
        reason: file.path,
      );
    }
  });

  test('the Android manifest takes the key from the build', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, contains('com.google.android.geo.API_KEY'));
    expect(manifest, contains(r'${googleMapsApiKey}'));
  });
}
