import 'package:azaman/providers/settings_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';

/// Brings the theme and the settings in step with the server. Both live in
/// one answer, so it is asked for once.
Future<void> loadPreferences(
  ApiClient api,
  ThemeProvider theme,
  SettingsProvider settings,
) async {
  final answer = api.get('/users/preferences');
  await Future.wait([
    theme.loadFromBackend(answer),
    settings.loadFromBackend(answer),
  ]);
}
