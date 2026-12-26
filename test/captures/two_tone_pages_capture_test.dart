// Pictures of flat pages that now wear the house's two tones.
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/two_tone_pages_capture_test.dart --update-goldens
//
// writes PNGs to docs/screenshots/two_tone_pages/.

import 'dart:io';

import 'package:azaman/providers/close_friends_provider.dart';
import 'package:azaman/screens/close_friends_screen.dart';
import 'package:azaman/screens/presence/nearby_preferences_screen.dart';
import 'package:azaman/screens/smart_route/smart_route_create_screen.dart';
import 'package:azaman/screens/susu/susu_warning_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/themed_app_backdrop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_kit.dart';

/// Set to `before` to draw the pictures of an older checkout.
final _when = Platform.environment['AZ_WHEN'] ?? 'after';

class _Friends extends CloseFriendsNotifier {
  _Friends(super.api) {
    state = const AsyncValue.data(CloseFriends(ids: {1, 3}, forStories: true));
  }

  @override
  Future<void> load() async {}
}

void main() {
  setUp(() => doodleNow = () => DateTime(2026, 6, 15));
  tearDown(() => doodleNow = DateTime.now);

  final pages = <String, Widget>{
    'close_friends': const CloseFriendsScreen(),
    'nearby': const NearbyPreferencesScreen(),
    'smart_route': const SmartRouteCreateScreen(),
    'susu_contract': const SusuWarningScreen(
      susuGroupId: 'g1',
      contributionUsdc: 10,
      frequency: 'WEEKLY',
      totalCycles: 5,
    ),
  };
  for (final MapEntry(key: name, value: page) in pages.entries) {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('$name $mode', (tester) async {
        tester.view.padding = const FakeViewPadding(top: 56);
        await capturePage(
          tester,
          file: 'two_tone_pages/${name}_${_when}_$mode.png',
          dark: dark,
          size: const Size(360, 640),
          // The way the app shows it: over the backdrop, on top of another page.
          page: ThemedAppBackdrop(
            child: Navigator(
              onGenerateInitialRoutes: (_, _) => [
                MaterialPageRoute<void>(builder: (_) => const SizedBox()),
                MaterialPageRoute<void>(builder: (_) => page),
              ],
            ),
          ),
          overrides: [
            closeFriendsProvider.overrideWith(
              (ref) => _Friends(ref.watch(apiClientProvider)),
            ),
            friendsToChooseProvider.overrideWith(
              (_) async => const [
                {'id': 1, 'displayName': 'Ama Serwaa'},
                {'id': 2, 'displayName': 'Kofi Mensah'},
                {'id': 3, 'displayName': 'Efua Boateng'},
              ],
            ),
          ],
        );
      }, skip: !capturing);
    }
  }
}
