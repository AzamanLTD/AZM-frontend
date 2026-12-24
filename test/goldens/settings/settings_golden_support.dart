// One way to draw a settings page for a golden: real fonts and icons, a fixed
// person, a fixed date for the doodles, and no motion.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider;
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/app_version_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/screens/settings/contact_details.dart';
import 'package:azaman/screens/settings/kept_chats.dart';
import 'package:azaman/screens/settings/privacy_preview.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/work_card.dart';
import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_lock.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_notices.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/security/app_lock_page.dart';

import '../golden_harness.dart';

const settingsGoldenRoot = Key('settings-golden');

bool _icons = false;
Future<void> _loadIcons() async {
  if (_icons) return;
  for (final (family, file) in [
    ('packages/hugeicons_pro/HugeIconsStroke', 'hugeicons-stroke.ttf'),
    ('packages/hugeicons_pro/HugeIconsSolid', 'hugeicons-solid.ttf'),
  ]) {
    final bytes = await File('test/goldens/fonts/$file').readAsBytes();
    await (FontLoader(
      family,
    )..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
  }
  _icons = true;
}

final settingsGoldenUser = User(
  id: 'u1',
  username: 'efua',
  displayName: 'Efua Sarpong',
  email: 'efua@mail.example',
  token: 't',
  role: 'USER',
  azamanId: 'AZM-8273941',
  kycStatus: KycStatus.verified,
);

class GoldenCard implements AzamanIdRepository {
  @override
  Future<AzamanIdData> load() async =>
      const AzamanIdData(username: 'efua', discoverable: true);
  @override
  Future<bool> setDiscoverable(bool enabled) async => enabled;
  @override
  Future<AzamanIdScanned> lookup(String number) => throw UnimplementedError();
}

class GoldenSafety implements SafetyService {
  @override
  Future<List<BlockedPerson>> blocks() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The security routes, with one answer for everybody: a password and Google, an
/// authenticator without backup codes, this phone and a computer.
ApiClient _securityApi() => ApiClient(
  client: MockClient((request) async {
    final path = request.url.path;
    final Object? body = path.endsWith('/sign-in-methods')
        ? {'hasPassword': true, 'google': true}
        : path.endsWith('/backup-codes')
        ? {'authenticatorOn': true, 'left': 0, 'total': 0}
        : path.endsWith('/sessions')
        ? {
            'sessions': [
              {
                'id': 'a',
                'device': 'Android App',
                'createdAt': '2026-05-12T09:10:00',
                'isCurrent': true,
              },
              {
                'id': 'b',
                'device': 'Chrome on Windows',
                'createdAt': '2026-05-11T18:12:00',
                'isCurrent': false,
              },
            ],
          }
        : null;
    return http.Response(jsonEncode(body ?? {}), body == null ? 404 : 200);
  }),
);

/// The choices the server keeps, as in the design.
ApiClient _choicesApi() => ApiClient(
  client: MockClient((request) async {
    final path = request.url.path;
    final Object? data = path.endsWith('/notification-choices')
        ? {
            'pushEnabled': true,
            'kinds': {
              'messages': true,
              'friends': true,
              'orders': true,
              'payments': true,
              'work': true,
              'news': false,
            },
            'alwaysOn': ['security'],
            'quietHours': {
              'enabled': true,
              'start': '22:00',
              'end': '07:00',
              'timeZone': 'Africa/Accra',
              'allow': <String, bool>{},
            },
          }
        : path.endsWith('/privacy-choices')
        ? {
            'lastSeen': 'FRIENDS',
            'readMarks': true,
            'friendRequests': 'EVERYONE',
            'groupAdds': 'FRIENDS',
            'stories': 'FRIENDS',
          }
        : null;
    return http.Response(
      jsonEncode({'success': data != null, 'data': data}),
      data == null ? 404 : 200,
    );
  }),
);

/// Three muted chats and four put away.
const _kept = KeptChats(
  chats: [
    InboxEntry(kind: InboxKind.friend, id: '1', title: 'kofi', muted: true),
    InboxEntry(kind: InboxKind.friend, id: '2', title: 'ama', muted: true),
    InboxEntry(
      kind: InboxKind.group,
      id: '3',
      title: 'Osu football',
      muted: true,
      archived: true,
    ),
    InboxEntry(kind: InboxKind.friend, id: '4', title: 'esi', archived: true),
    InboxEntry(kind: InboxKind.friend, id: '5', title: 'yaw', archived: true),
    InboxEntry(kind: InboxKind.friend, id: '6', title: 'abena', archived: true),
  ],
);

class GoldenDoor extends PhoneNoticesDoor {
  const GoldenDoor(this.says);
  final PhoneNotices says;
  @override
  Future<PhoneNotices?> look() async => says;
}

class _GoldenUnlock implements AppUnlockGateway {
  @override
  Future<AppUnlockCapabilities> capabilities() async =>
      const AppUnlockCapabilities(
        pinConfigured: true,
        authenticatorConfigured: true,
        phoneVerified: true,
        smsUnlockAvailable: true,
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A phone whose own sheet stays closed.
class _GoldenPhone extends PhoneLock {
  @override
  Future<bool> get ready async => true;
  @override
  Future<bool> get hasFinger async => true;
  @override
  Future<bool> get allowed async => true;
  @override
  Future<bool> ask(String reason) async => false;
}

/// Draws [page] at 390 wide and [height] high.
Future<void> pumpSettingsGolden(
  WidgetTester tester,
  Widget page, {
  required bool dark,
  required double height,
  PhoneNotices phone = PhoneNotices.allowed,
  bool online = true,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  doodleNow = () => DateTime(2026, 5, 12);
  addTearDown(() => doodleNow = DateTime.now);
  securityNow = () => DateTime(2026, 5, 12, 9, 12);
  addTearDown(() => securityNow = DateTime.now);
  previewNow = () => DateTime(2026, 5, 12, 9, 12);
  addTearDown(() => previewNow = DateTime.now);
  FlutterSecureStorage.setMockInitialValues({});
  SharedPreferences.setMockInitialValues({
    'azaman_theme': dark ? 1 : 0,
    appLockKey('u1'): true,
    ...prefs,
  });
  final theme = ThemeProvider();
  await tester.runAsync(() async {
    await loadGoldenFonts();
    await _loadIcons();
    for (var i = 0; i < 200 && !theme.isLoaded; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  });
  final lock = AppLock(sheetUp: () => false);
  await lock.identity('u1', signedOut: false);
  final securityApi = _securityApi();
  tester.view
    ..physicalSize = Size(390 * 2, height * 2)
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        launchEditionServerProvider.overrideWith((ref) => true),
        themeProvider.overrideWith((ref) => theme),
        currentUserProvider.overrideWith(
          (ref) => Stream.value(settingsGoldenUser),
        ),
        appVersionProvider.overrideWith((ref) async => '1.0.0'),
        contactDetailsProvider.overrideWith(
          (ref) async => const ContactDetails(
            phone: '+233200004210',
            phoneVerified: true,
            email: 'efua@mail.example',
          ),
        ),
        azamanIdRepositoryProvider.overrideWithValue(GoldenCard()),
        safetyServiceProvider.overrideWithValue(GoldenSafety()),
        workEntriesProvider.overrideWithValue(const [
          WorkEntry(name: 'Adom Kitchen', owner: false, workplaceId: 'a'),
          WorkEntry(name: 'Osu Hotel', owner: false, workplaceId: 'b'),
        ]),
        phoneStorageProvider.overrideWith(
          (ref) async => const PhoneStorage(
            chat: 214 << 20,
            stories: 61 << 20,
            pictures: 280 << 20,
            total: 312 << 20,
          ),
        ),
        securityApiClientProvider.overrideWithValue(securityApi),
        apiClientProvider.overrideWithValue(_choicesApi()),
        phoneNoticesDoorProvider.overrideWithValue(GoldenDoor(phone)),
        phoneTimeZoneProvider.overrideWith((ref) async => 'Africa/Accra'),
        isOnlineProvider.overrideWithValue(online),
        keptChatsProvider.overrideWithValue(_kept),
        accountDeletionServiceProvider.overrideWithValue(
          AccountDeletionService(securityApi),
        ),
        appUnlockGatewayProvider.overrideWithValue(_GoldenUnlock()),
        phoneLockProvider.overrideWithValue(_GoldenPhone()),
        appLockProvider.overrideWith((ref) => lock),
        azBenchmarkProvider.overrideWithValue(() async => Duration.zero),
        ...overrides,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeProvider.getThemeData(
          dark ? AzamanTheme.dark : AzamanTheme.light,
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            padding: const EdgeInsets.only(top: 44),
          ),
          child: RepaintBoundary(key: settingsGoldenRoot, child: child),
        ),
        // Over another page, so the header has its back button.
        initialRoute: '/page',
        routes: {'/': (_) => const SizedBox(), '/page': (_) => page},
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}
