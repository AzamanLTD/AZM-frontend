import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';

void main() {
  test('missing preference => light (the default)', () async {
    SharedPreferences.setMockInitialValues({});
    final provider = ThemeProvider();
    await Future<void>.delayed(Duration.zero);
    expect(provider.currentTheme, AzamanTheme.light);
  });

  test('explicitly saved light => light (default != forced)', () async {
    SharedPreferences.setMockInitialValues({'azaman_theme': 0});
    final provider = ThemeProvider();
    await Future<void>.delayed(Duration.zero);
    expect(provider.currentTheme, AzamanTheme.light);
  });

  test('explicitly saved dark => dark', () async {
    SharedPreferences.setMockInitialValues({'azaman_theme': 1});
    final provider = ThemeProvider();
    await Future<void>.delayed(Duration.zero);
    expect(provider.currentTheme, AzamanTheme.dark);
  });

  test('legacy midnight (2) migrates safely to dark', () async {
    SharedPreferences.setMockInitialValues({'azaman_theme': 2});
    final provider = ThemeProvider();
    await Future<void>.delayed(Duration.zero);
    expect(provider.currentTheme, AzamanTheme.dark);
  });

  test('corrupt out-of-range value falls back to the light default', () async {
    SharedPreferences.setMockInitialValues({'azaman_theme': 99});
    final provider = ThemeProvider();
    await Future<void>.delayed(Duration.zero);
    expect(provider.currentTheme, AzamanTheme.light);
  });
}
