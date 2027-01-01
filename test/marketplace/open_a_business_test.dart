// Opening a business: three short steps on one page. A tap picks the kind,
// only a name is needed, going back loses nothing, and what the server
// refuses is said beside the thing it is about.

import 'dart:async';
import 'dart:io';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/business_register_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Service extends BusinessService {
  final sent = <Map<String, dynamic>>[];
  bool suspended = false;
  Object? refuses;
  Object? pictureFails;
  int pictures = 0;
  Completer<void>? holdPicture;

  @override
  Future<String> uploadBusinessImage(
    File file, {
    String folder = 'products',
    Map<String, String>? headers,
  }) async {
    pictures++;
    await holdPicture?.future;
    if (pictureFails case final error?) throw error;
    return 'https://pictures.test/$folder.png';
  }

  @override
  Future<BusinessProfile> registerBusiness(Map<String, dynamic> data) async {
    sent.add(data);
    if (refuses case final error?) throw error;
    return BusinessProfile.fromJson({
      'id': 'b1',
      'isSuspended': suspended,
      'bizId': 'BIZ-1',
      'businessName': data['businessName'],
      'category': data['category'],
    });
  }

  @override
  Future<BusinessProfile?> getMyBusiness() async => null;
}

class _Mine extends MyBusinessNotifier {
  _Mine(super.service);
}

Future<_Service> _open(
  WidgetTester tester, {
  bool still = true,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(400, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final service = _Service();
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home')),
      ),
      GoRoute(
        path: '/business/register',
        builder: (_, _) => const BusinessRegisterScreen(),
      ),
      GoRoute(
        path: '/business-market/dashboard',
        builder: (_, _) => const Scaffold(body: Text('owner space')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        businessServiceProvider.overrideWithValue(service),
        myBusinessProvider.overrideWith((ref) => _Mine(service)),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
      ),
    ),
  );
  unawaited(router.push('/business/register'));
  await _settle(tester);
  return service;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.tap(_key(key));
  await _settle(tester);
}

Future<void> _toLastStep(WidgetTester tester, [String kind = 'RETAIL']) async {
  await _tap(tester, 'kind-$kind');
  await tester.enterText(_key('business-name'), 'Makola Trading');
  await _tap(tester, 'business-on');
}

void main() {
  testWidgets(
    'a restricted owner and a suspended business are distinct from a phone issue',
    (tester) async {
      final service = await _open(tester);
      await _toLastStep(tester);
      await tester.enterText(_key('business-phone'), '0240000001');
      service.refuses = const BusinessServiceException(
        statusCode: 403,
        code: 'BANNED',
        message: 'Account is banned.',
      );
      await _tap(tester, 'business-open');
      expect(
        find.textContaining('This Azaman account is restricted'),
        findsOneWidget,
      );
      service.refuses = null;
      service.suspended = true;
      await _tap(tester, 'business-open');
      expect(
        find.textContaining('Your existing business is suspended'),
        findsOneWidget,
      );
      expect(find.text('0240000001'), findsOneWidget);
      expect(find.textContaining('is on Azaman.'), findsNothing);
    },
  );

  testWidgets('a kind, a name and one press open a business', (tester) async {
    final service = await _open(tester);
    expect(find.text('What do you do?'), findsOneWidget);
    await _toLastStep(tester);
    expect(find.text('Where are you?'), findsOneWidget);
    await _tap(tester, 'business-open');
    expect(service.sent.single, {
      'businessName': 'Makola Trading',
      'category': 'RETAIL',
      'country': 'GH',
    });
    expect(find.text('owner space'), findsOneWidget);
  });

  testWidgets('everything typed reaches the server', (tester) async {
    final service = await _open(tester);
    await _toLastStep(tester, 'FOOD_BEVERAGE');
    await tester.enterText(_key('business-address'), 'Osu');
    await tester.enterText(_key('business-phone'), '0245550142');
    await _tap(tester, 'business-more');
    await tester.enterText(_key('business-about'), 'Waakye from six');
    await _tap(tester, 'business-open');
    expect(service.sent.single, {
      'businessName': 'Makola Trading',
      'category': 'FOOD_BEVERAGE',
      'country': 'GH',
      'address': 'Osu',
      'phoneNumber': '0245550142',
      'description': 'Waakye from six',
    });
  });

  testWidgets('a name is needed, and back keeps it', (tester) async {
    await _open(tester);
    await _tap(tester, 'kind-RETAIL');
    await _tap(tester, 'business-on');
    expect(find.text('Give it a name of at least 2 letters.'), findsOneWidget);

    await tester.enterText(_key('business-name'), 'Makola Trading');
    await _tap(tester, 'business-on');
    await _tap(tester, 'two_tone_back');
    expect(find.text('What is it called?'), findsOneWidget);
    expect(find.text('Makola Trading'), findsNWidgets(2)); // field and card
    await _tap(tester, 'two_tone_back');
    expect(find.text('What do you do?'), findsOneWidget);
    // The first step asks before the name is thrown away.
    await _tap(tester, 'two_tone_back');
    expect(find.text('Leave without saving?'), findsOneWidget);
  });

  testWidgets('a refused name is said beside the name', (tester) async {
    final service = await _open(tester);
    service.refuses = ApiException(
      message: 'Names with Azaman in them are kept for our team.',
      statusCode: 400,
      code: 'NAME_USES_AZAMAN',
    );
    await _toLastStep(tester);
    await _tap(tester, 'business-open');
    expect(find.text('What is it called?'), findsOneWidget);
    expect(find.textContaining('kept for our team'), findsOneWidget);
    expect(find.text('owner space'), findsNothing);
  });

  testWidgets('a kind the server cannot keep yet goes back to the kinds', (
    tester,
  ) async {
    final service = await _open(tester);
    service.refuses = ApiException(
      message: 'Fuel is not open yet.',
      statusCode: 400,
      code: 'CATEGORY_NOT_AVAILABLE',
    );
    await _toLastStep(tester, 'FUEL');
    await _tap(tester, 'business-open');
    expect(find.text('What do you do?'), findsOneWidget);
    expect(find.text('Fuel is not open yet.'), findsOneWidget);
  });

  testWidgets('no answer keeps everything and offers the same press', (
    tester,
  ) async {
    final service = await _open(tester);
    service.refuses = const SocketException('down');
    await _toLastStep(tester);
    await _tap(tester, 'business-open');
    expect(find.textContaining('No connection'), findsOneWidget);
    service.refuses = null;
    await _tap(tester, 'business-open');
    expect(find.text('owner space'), findsOneWidget);
  });

  group('the picture', () {
    late Future<File?> Function() before;
    setUp(() {
      before = pickBusinessPicture;
      pickBusinessPicture = () async => File('none.png');
    });
    tearDown(() => pickBusinessPicture = before);

    testWidgets('is waited for when it is still on its way', (tester) async {
      final service = await _open(tester);
      service.holdPicture = Completer<void>();
      await _tap(tester, 'kind-RETAIL');
      await _tap(tester, 'business-picture');
      await tester.enterText(_key('business-name'), 'Makola Trading');
      await _tap(tester, 'business-on');
      await _tap(tester, 'business-open');
      expect(service.sent, isEmpty);
      service.holdPicture!.complete();
      await _settle(tester);
      expect(service.sent.single['logoUrl'], 'https://pictures.test/logos.png');
    });

    testWidgets('that did not arrive is said, and can be sent again', (
      tester,
    ) async {
      final service = await _open(tester);
      service.pictureFails = const SocketException('down');
      await _tap(tester, 'kind-RETAIL');
      await _tap(tester, 'business-picture');
      expect(find.text('The picture did not reach us.'), findsOneWidget);
      service.pictureFails = null;
      await tester.tap(find.text('Send again'));
      await _settle(tester);
      expect(find.text('The picture did not reach us.'), findsNothing);
      expect(service.pictures, 2);
    });
  });

  testWidgets('the steps slide and leave nothing behind', (tester) async {
    await _open(tester, still: false);
    await tester.tap(_key('kind-RETAIL'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_key('kind-RETAIL'), findsOneWidget);
    expect(_key('business-name'), findsOneWidget);
    await _settle(tester);
    expect(_key('kind-RETAIL'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits at large text', (tester) async {
    await _open(tester, textScale: 1.6);
    expect(tester.takeException(), isNull);
    await _toLastStep(tester);
    await _tap(tester, 'business-more');
    expect(tester.takeException(), isNull);
  });
}
