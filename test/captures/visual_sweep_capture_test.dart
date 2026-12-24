// =============================================================================
// VISUAL SWEEP: key screens at three phone sizes, light and dark, large text.
//
// Not a golden comparison: renders the real screens with fixture data so a
// design audit can look at them. Only runs when AZ_CAPTURE is set:
//
//   AZ_CAPTURE=1 flutter test test/captures/visual_sweep_capture_test.dart
//
// and writes PNGs to .screenshots/sweep/ (untracked).
// =============================================================================

import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/azaman_id/azaman_id_hat.dart';
import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/azaman_id/azaman_id_scan_result.dart';
import 'package:azaman/azaman_id/azaman_id_screen.dart';
import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/home_screen.dart';
import 'package:azaman/screens/loyalty_cards_screen.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/screens/onboarding_screen.dart';
import 'package:azaman/screens/send_money_screen.dart';
import 'package:azaman/screens/settings_screen.dart';
import 'package:azaman/screens/wallet/convert_screen.dart';
import 'package:azaman/screens/wallet/wallet_pass_screen.dart';
import 'package:azaman/services/business_service.dart';

import '../goldens/golden_harness.dart';
import 'package:azaman/screens/auth/login_screen.dart';
import 'package:azaman/screens/auth/signup_screen.dart';
import 'package:azaman/screens/auth/phone_verification_screen.dart';
import 'package:azaman/screens/savings_screen.dart';
import 'package:azaman/screens/receive_screen.dart';
import 'package:azaman/screens/transaction_history_screen.dart';
import 'package:azaman/screens/deposit_screen.dart';
import 'package:azaman/screens/marketplace/my_orders_screen.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

/// Large text: 1.3x, the common accessibility step, unless AZ_TEXT says
/// another (AZ_TEXT=2 for 200%).
final _textScale =
    double.tryParse(Platform.environment['AZ_TEXT'] ?? '') ?? 1.3;

const _sizes = <Size>[Size(360, 640), Size(390, 844), Size(412, 915)];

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

User _user() => User(
  id: 'u1',
  username: 'kofi',
  email: 'kofi@example.com',
  token: 't',
  role: 'USER',
  azamanId: 'AZM-8273941',
  kycStatus: KycStatus.verified,
);

class _IdRepo implements AzamanIdRepository {
  @override
  Future<AzamanIdData> load() async => AzamanIdData(
    displayName: 'Kofi Mensah',
    username: 'kofi_mensah',
    azamanNumber: 'AZM-123456789',
    memberSince: DateTime.utc(2025, 10, 3, 12),
    discoverable: true,
    seal: AzamanIdSeal.verified,
  );

  @override
  Future<bool> setDiscoverable(bool enabled) async => enabled;

  @override
  Future<AzamanIdScanned> lookup(String number) async =>
      AzamanIdScanned(number: number);
}

Map<String, dynamic> _card(
  String id,
  String type,
  String biz, {
  int stamps = 0,
  num? points,
  String? color,
  int redeemed = 0,
}) => {
  'id': id,
  'stampsCollected': stamps,
  'pointsBalance': ?points,
  'totalRewardsRedeemed': redeemed,
  'loyaltyProgram': {
    'id': 'p$id',
    'type': type,
    'name': 'Loyalty',
    'stampsRequired': 10,
    'rewardDescription': 'Free item',
    'cardColor': ?color,
    'businessProfile': {'businessName': biz},
  },
};

class _FullCards extends LoyaltyCardsNotifier {
  @override
  Future<void> load() async {
    state = AsyncValue.data(<Map<String, dynamic>>[
      _card(
        'c1',
        'STAMP',
        'Mama Esi Kitchen',
        stamps: 7,
        color: '#0E7C66',
        redeemed: 2,
      ),
      _card('c2', 'STAMP', 'Osu Bites', stamps: 10, color: '#B5451B'),
      _card('c3', 'POINTS', 'Accra Fresh Mart', points: 240),
    ]);
  }
}

class _Cards extends LoyaltyCardsNotifier {
  @override
  Future<void> load() async {
    state = const AsyncValue.data(<Map<String, dynamic>>[]);
  }
}

class _QuietSearch extends BusinessSearchNotifier {
  _QuietSearch() : super(BusinessService());

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {}
}

class _FakeFriends extends FriendProvider {
  _FakeFriends(super.ref, {required int count}) {
    isLoading = false;
    friends = [
      for (var i = 0; i < count; i++)
        {
          'friendshipId': 'f$i',
          'unreadCount': i == 0 ? 3 : 0,
          'friend': {
            'id': 100 + i,
            'username': const ['ama', 'kwame', 'efua'][i % 3],
          },
          'latestMessage': {
            'content':
                'Message number $i, a little longer so it has to truncate',
            'createdAt': DateTime(2026, 12, 14, 9, i).toIso8601String(),
          },
        },
    ];
  }

  @override
  Future<void> refreshAll() async {}
  @override
  Future<void> fetchFriends() async {}
  @override
  Future<void> fetchUnreadCount() async {}
}

class _FakeFeed extends StoryFeedNotifier {
  _FakeFeed() {
    state = const AsyncValue.data([]);
  }
  @override
  Future<void> load() async {}
}

class _FakeGroups extends GroupListNotifier {
  @override
  Future<List<GroupSummary>> build() async => const [];
}

List<Override> _inbox(int count) => [
  friendProvider.overrideWith((ref) => _FakeFriends(ref, count: count)),
  storyFeedProvider.overrideWith((ref) => _FakeFeed()),
  groupListProvider.overrideWith(() => _FakeGroups()),
];

class _Screen {
  const _Screen(this.name, this.build, [this.overrides = _none]);
  final String name;
  final Widget Function() build;
  final List<Override> Function() overrides;
}

List<Override> _none() => const [];

/// Every page also has to stand at 200% text on a 360 wide phone, in every
/// ordinary test run: nothing may overflow.
Future<void> _stands(WidgetTester tester, _Screen screen) async {
  final faults = <String>[];
  final report = FlutterError.onError;
  FlutterError.onError = (details) {
    final said = details.exceptionAsString();
    if (said.contains('overflowed by')) {
      faults.add(said.split('\n').first);
    } else {
      report?.call(details);
    }
  };
  try {
    await _show(
      tester,
      screen,
      size: const Size(360, 740),
      dark: false,
      textScale: 2,
    );
  } finally {
    FlutterError.onError = report;
  }
  expect(faults, isEmpty);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _show(
  WidgetTester tester,
  _Screen screen, {
  required Size size,
  required bool dark,
  double textScale = 1.3,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.runAsync(_fonts);
  final theme = ThemeProvider();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  final base = ThemeProvider.getThemeData(
    dark ? AzamanTheme.dark : AzamanTheme.light,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => theme),
        currentUserProvider.overrideWith((ref) => Stream.value(_user())),
        ...screen.overrides(),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: base.copyWith(
            textTheme: base.textTheme.apply(fontFamily: kGoldenFontFamily),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              padding: const EdgeInsets.only(top: 24),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: screen.build(),
        ),
      ),
    ),
  );
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _shot(
  WidgetTester tester,
  _Screen screen, {
  required Size size,
  required bool dark,
}) async {
  await _show(tester, screen, size: size, dark: dark, textScale: _textScale);
  final err = tester.takeException();
  final label =
      '${size.width.toInt()}x${size.height.toInt()}_${dark ? 'dark' : 'light'}';
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('capture-root')),
    );
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = (await image.toByteData(format: ImageByteFormat.png))!;
    Directory('.screenshots/sweep').createSync(recursive: true);
    File(
      '.screenshots/sweep/${screen.name}_$label.png',
    ).writeAsBytesSync(data.buffer.asUint8List());
    if (err != null) {
      File(
        '.screenshots/sweep/${screen.name}_$label.err.txt',
      ).writeAsStringSync(err.toString());
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('com.llfbandit.record/messages'),
        (call) async => null,
      );

  List<Override> market() => [
    businessSearchProvider.overrideWith((ref) => _QuietSearch()),
  ];
  final screens = <_Screen>[
    _Screen('home', () => const AzamanHomePage()),
    _Screen('chat_inbox', () => const FriendsHubScreen(), () => _inbox(6)),
    _Screen(
      'chat_inbox_empty',
      () => const FriendsHubScreen(),
      () => _inbox(0),
    ),
    _Screen(
      'chat',
      () => const FriendChatScreen(
        friendshipId: 'f1',
        friendUsername: 'ama',
        friendId: 2,
      ),
    ),
    _Screen('sign_in', () => const LoginScreen()),
    _Screen('sign_up', () => const SignUpScreen()),
    _Screen('phone', () => const PhoneVerificationScreen()),
    _Screen('save', () => const SavingsScreen()),
    _Screen('receive', () => const ReceiveScreen()),
    _Screen('activity', () => const TransactionHistoryScreen()),
    _Screen('add_money', () => const DepositScreen()),
    _Screen('orders', () => const MyOrdersScreen()),
    _Screen('onboarding', () => const OnboardingScreen()),
    _Screen('cart', () => const CartScreen()),
    _Screen('convert', () => const ConvertScreen()),
    _Screen('send_money', () => const SendMoneyScreen()),
    _Screen(
      'wallet_pass',
      () => const WalletPassScreen(
        passType: 'loyalty',
        itemId: 'c1',
        title: 'Coffee card',
      ),
    ),
    _Screen('market_home', () => const MarketplaceHomeScreen(), market),
    _Screen(
      'market_eat',
      () => const MarketplaceHomeScreen(initialCategory: 'FOOD_BEVERAGE'),
      market,
    ),
    _Screen(
      'market_shop',
      () => const MarketplaceHomeScreen(initialCategory: 'RETAIL'),
      market,
    ),
    _Screen(
      'market_stay',
      () => const MarketplaceHomeScreen(initialCategory: 'HOSPITALITY'),
      market,
    ),
    _Screen(
      'market_ride',
      () => const MarketplaceHomeScreen(initialCategory: 'LOGISTICS'),
      market,
    ),
    _Screen('market_fuel', () => const FuelEntranceScreen(isDark: false)),
    _Screen('settings', () => const SettingsScreen()),
    _Screen(
      'azaman_id',
      () => const AzamanIdScreen(),
      () => [
        azamanIdRepositoryProvider.overrideWithValue(_IdRepo()),
        azamanIdHatProvider.overrideWith(
          (ref) async => const AzamanIdHat.customer(),
        ),
      ],
    ),
    _Screen(
      'loyalty_full',
      () => const LoyaltyCardsScreen(),
      () => [loyaltyCardsProvider.overrideWith((ref) => _FullCards()..load())],
    ),
    _Screen(
      'loyalty_empty',
      () => const LoyaltyCardsScreen(),
      () => [loyaltyCardsProvider.overrideWith((ref) => _Cards()..load())],
    ),
  ];

  for (final s in screens) {
    testWidgets(
      '${s.name} stands at 200% text on a 360 wide phone',
      (tester) => _stands(tester, s),
    );
    for (final size in _sizes) {
      for (final dark in [false, true]) {
        testWidgets(
          '${s.name} ${size.width.toInt()} ${dark ? 'dark' : 'light'}',
          (tester) => _shot(tester, s, size: size, dark: dark),
          skip: !_capture,
        );
      }
    }
  }
}
