import 'dart:async';
import 'dart:convert';

import 'package:azaman/config.dart';
import 'package:azaman/marketplace/fuel/driver_fuel_page.dart';
import 'package:azaman/marketplace/fuel/fuel_notice_landing.dart';
import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/app_router.dart' show createAppRouter;
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _Driver extends AuthProvider {
  String? id = '7';

  @override
  User? get user => id == null ? null : User.fromJson({'id': id});

  void switchTo(String? next) {
    id = next;
    notifyListeners();
  }
}

http.Response _reply(String? status) {
  final created = DateTime.now().toUtc().subtract(const Duration(seconds: 10));
  return http.Response(
    jsonEncode({
      'success': true,
      'request': status == null
          ? null
          : {
              'id': 'real',
              'station': 'Central branch',
              'locationId': 'central',
              'businessProfileId': 'merchant',
              'grade': 'PETROL',
              'reference': 'PG837Y',
              'amountGhs': '100.00',
              'createdAt': created.toIso8601String(),
              'expiresAt': created
                  .add(const Duration(minutes: 10))
                  .toIso8601String(),
              'status': status,
              'acknowledgedAt': status == 'ACKNOWLEDGED'
                  ? created.add(const Duration(seconds: 5)).toIso8601String()
                  : null,
            },
    }),
    200,
  );
}

class _Wire extends Fake implements ApiClient {
  final reads = <String>[];
  Future<http.Response> Function() answer = () async => _reply('ACKNOWLEDGED');

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    expect(requireAuth, isTrue);
    reads.add(endpoint);
    return answer();
  }
}

void main() {
  late _Wire wire;
  late _Driver member;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    wire = _Wire();
    member = _Driver();
  });

  Future<void> open(
    WidgetTester tester, {
    Widget child = const FuelNoticeLanding(),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(wire),
          authProvider.overrideWith((ref) => member),
        ],
        child: MaterialApp(home: child),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'a marketplace Fuel notice can display only the signed-in request',
    (tester) async {
      final router = createAppRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final context = tester.element(find.byType(ScaffoldMessenger));
      Widget destination(String path) {
        final matches = router.configuration.findMatch(Uri.parse(path));
        final match = matches.last;
        return match.route.builder!(
          context,
          match.buildState(router.configuration, matches),
        );
      }

      expect(destination('/business-market'), isA<MarketplaceHomeScreen>());
      expect(
        (destination('/business-market?category=RETAIL')
                as MarketplaceHomeScreen)
            .initialCategory,
        'RETAIL',
      );
      final path = NotificationActionDispatcher.resolve({
        'route': '/business-market',
        'action': 'OPEN_MARKETPLACE',
        'category': 'FUEL',
      }).route!;
      expect(path, '/business-market?category=FUEL');
      final page = destination(
        '$path&locationId=wrong&amountGhs=1.00&reference=ABCDEF',
      );
      expect(page, isA<FuelNoticeLanding>());
      await open(tester, child: page);
      await tester.pumpAndSettle();
      final status = tester.widget<DriverFuelPage>(find.byType(DriverFuelPage));
      expect(status.businessId, 'merchant');
      expect(status.initialRequest?.locationId, 'central');
      expect(status.initialRequest?.amountGhs, '100.00');
      expect(find.text('Central branch'), findsOneWidget);
      expect(find.text('PG837Y'), findsOneWidget);
      expect(find.text('Attendant acknowledged'), findsOneWidget);
      expect(find.text('New request'), findsNothing);
      expect(find.byType(AmountKeypad), findsNothing);
      expect(wire.reads, ['/business/fuel-requests/current']);
      await tester.ensureVisible(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.byType(FuelEntranceScreen), findsOneWidget);
      expect(wire.reads, hasLength(1));
    },
  );

  testWidgets(
    'a failed read can retry and an absent request opens the directory',
    (tester) async {
      wire.answer = () async => throw TimeoutException('lost');
      await open(tester);
      await tester.pumpAndSettle();
      expect(find.byType(FuelEntranceScreen), findsNothing);
      expect(find.byType(AmountKeypad), findsNothing);
      wire.answer = () async => _reply(null);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(wire.reads, hasLength(2));
      expect(find.byType(FuelEntranceScreen), findsOneWidget);
    },
  );

  testWidgets('changing accounts drops an outstanding read and its reference', (
    tester,
  ) async {
    final old = Completer<http.Response>();
    wire.answer = () => old.future;
    await open(tester);
    wire.answer = () async => _reply(null);
    member.switchTo('8');
    await tester.pumpAndSettle();
    old.complete(_reply('PENDING'));
    await tester.pumpAndSettle();
    expect(wire.reads, hasLength(2));
    expect(find.text('PG837Y'), findsNothing);
    expect(find.byType(FuelEntranceScreen), findsOneWidget);
    member.switchTo(null);
    await tester.pumpAndSettle();
    expect(wire.reads, hasLength(2));
  });

  testWidgets('demo opens the directory without any driver lookup', (
    tester,
  ) async {
    addTearDown(AppConfig.clearDemoModeOverrideForTest);
    AppConfig.enableDemoMode();
    await open(tester);
    await tester.pumpAndSettle();
    expect(find.byType(FuelEntranceScreen), findsOneWidget);
    expect(wire.reads, isEmpty);
  });
}
