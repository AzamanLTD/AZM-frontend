// =============================================================================
// NOTIFICATION CENTER — phone-size screenshots.
//
// Not a golden comparison: these render the real page and the bell's panel
// with a realistic set of answers so a pull request can show what they look
// like. They only run when AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/notification_center_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/notification_center/.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/notification_hub_screen.dart';
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/widgets/notification_overlay.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');
final _now = DateTime(2026, 12, 24, 10, 24);

Future<void> _fonts() async {
  await loadGoldenFonts();
  for (final (family, path) in const [
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsSolid',
      'test/goldens/fonts/hugeicons-solid.ttf',
    ),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
}

class _Notes extends StateNotifier<List<AppNotification>>
    implements NotificationNotifier {
  _Notes() : super(_rows);
  @override
  Future<void> refresh() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Friends extends FriendProvider {
  _Friends(super.ref) {
    friends = [
      {
        'friendshipId': 'f1',
        'friend': {'id': 'u1', 'username': 'esi', 'displayName': 'Esi'},
      },
    ];
  }
}

AppNotification _n(
  String id,
  String title,
  String body,
  NotificationCategory category,
  Duration ago, {
  Map<String, dynamic>? payload,
  bool read = false,
}) => AppNotification(
  id: id,
  title: title,
  body: body,
  category: category,
  actionPayload: payload,
  createdAt: _now.subtract(ago),
  isRead: read,
);

const _chat = {'action': 'OPEN_CHAT', 'friendshipId': 'f1'};

final _rows = [
  _n(
    '1',
    'Esi',
    'We saved you a seat by the window',
    NotificationCategory.chat,
    const Duration(minutes: 4),
    payload: _chat,
  ),
  _n(
    '2',
    'Esi',
    'Are you coming?',
    NotificationCategory.chat,
    const Duration(minutes: 9),
    payload: _chat,
  ),
  _n(
    '3',
    'Order packed',
    'Corner Kitchen packed your order. The rider is next.',
    NotificationCategory.money,
    const Duration(minutes: 31),
    payload: {'action': 'OPEN_ORDER', 'orderId': 'o1'},
  ),
  _n(
    '4',
    'New sign-in',
    'Your account was opened on a new phone in Accra.',
    NotificationCategory.securityAccount,
    const Duration(hours: 2),
  ),
  _n(
    '5',
    'Bill from Osu Dental',
    'A bill is waiting for you.',
    NotificationCategory.money,
    const Duration(hours: 20),
    payload: {'route': '/bills'},
    read: true,
  ),
  _n(
    '6',
    'Seats confirmed',
    'Accra to Kumasi, tomorrow at 06:30.',
    NotificationCategory.general,
    const Duration(hours: 23),
    payload: {'action': 'OPEN_TRANSIT_TRIPS'},
    read: true,
  ),
];

final _feed = NotificationFeed(
  status: FeedStatus.ready,
  stores: const {'o1': (photoUrl: null, name: 'Corner Kitchen')},
  needs: [
    ...friendRequestTickets([
      {
        'id': 'r1',
        'message': 'We met at the market',
        'requester': {'displayName': 'Kwame Boateng'},
      },
    ]),
    const NeedsYouItem(
      key: 'payBill:b1',
      id: 'b1',
      title: 'Bill \u00B7 GH\u20B5 120.00',
      detail: 'Osu Dental \u00B7 INV-204',
      icon: Icons.receipt_long,
      color: 0xFF6D28D9,
      primary: NeedsYouButton('See the bill', NeedsYouVerb.open, route: '/x'),
    ),
  ],
  live: [
    ...liveOrders(
      [
        {
          'id': 'o1',
          'status': 'PAID',
          'fulfilment': 'DELIVERY',
          'shopStage': 'OUT_FOR_DELIVERY',
          'businessProfile': {'businessName': 'Corner Kitchen'},
        },
      ],
      arrivals: {'o1': _now.add(const Duration(minutes: 12))},
    ),
    const LiveItem(
      kind: LiveKind.trip,
      id: 't1',
      title: 'Accra to Kumasi',
      status: 'Leaves tomorrow at 06:30 \u00B7 Coastline',
      vehicleType: 'COACH',
      route: '/x',
    ),
  ],
);

Future<void> _shoot(WidgetTester tester, String shot, bool dark) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = const Size(390, 1240) * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  // The printed cards read the phone's tilt, which a test does not have.
  tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/sensors/method'),
      (_) async => null,
    )
    ..setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/sensors/accelerometer'),
      (_) async => null,
    );
  await tester.runAsync(_fonts);
  final theme = ThemeProvider();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  BuildContext? page;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => theme),
        notificationProvider.overrideWith((ref) => _Notes()),
        notificationLoadProvider.overrideWith(
          (ref) => NotificationLoadState.loaded,
        ),
        friendProvider.overrideWith((ref) => _Friends(ref)),
        notificationNowProvider.overrideWithValue(() => _now),
        notificationFeedProvider.overrideWith((ref) => _feed),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: shot == 'page'
              ? const NotificationHubScreen()
              : Builder(
                  builder: (context) {
                    page = context;
                    // Home's own upper tone, which the glass lies over.
                    return Scaffold(
                      backgroundColor: dark ? Colors.black : Colors.white,
                    );
                  },
                ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  if (shot == 'panel') {
    NotificationOverlay.show(page!);
    await tester.pump();
  }
  // Pictures are decoded outside the test's own clock.
  await tester.runAsync(() async {
    for (final image in find.byType(Image).evaluate()) {
      await precacheImage((image.widget as Image).image, image);
    }
  });
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/notification_center/'
      '${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
}

void main() {
  for (final shot in ['page', 'panel']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Notification Center, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _shoot(tester, shot, dark),
        skip: !_capture,
      );
    }
  }
}
