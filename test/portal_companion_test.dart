// "Pair with the portal": a staff member scans the portal's code, the phone
// is paired for the shift, codes are sent to the portal page, and the phone
// ends the pairing. A wrong code and the server's refusals read plainly.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/portal_companion_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/device_pairing_service.dart';

final _token = 'k' * 43;

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class _Server {
  final calls = <String>[];
  final bodies = <Map<String, dynamic>>[];
  Map<String, dynamic>? pairing;
  String? refuse;
  bool delivered = true;
  bool receipt = true;
  bool offline = false;
  Completer<void>? wait;
  bool wrongLeave = false;

  late final client = MockClient((req) async {
    final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
    calls.add('${req.method} $path');
    final body = req.body.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(req.body) as Map);
    bodies.add(body);
    if (refuse != null && req.method == 'POST') {
      return _json({'success': false, 'code': refuse, 'message': 'no'}, 409);
    }
    if (path == '/devices/pairings/me') {
      if (offline) return _json({'success': false});
      return _json({'success': true, 'pairing': pairing});
    }
    if (path == '/devices/pairings/claim') {
      pairing = {
        'id': 'p1',
        'label': 'Front counter',
        'status': 'PAIRED',
        'deviceName': body['deviceName'],
        'endsAt': '2026-12-08T22:00:00.000Z',
        'business': {'id': 'bp-1', 'name': 'Chop Bar'},
      };
      return _json({
        'success': true,
        'pairing': pairing,
        'business': {'id': 'bp-1', 'name': 'Chop Bar'},
        'permissions': [],
      });
    }
    if (path.endsWith('/scan')) {
      await wait?.future;
      return _json({
        'success': true,
        'delivered': delivered,
        if (receipt) 'receivedByPortal': true,
      });
    }
    if (path.endsWith('/leave')) {
      pairing = null;
      return _json({
        'success': true,
        'pairing': {'id': wrongLeave ? 'wrong' : 'p1', 'status': 'ENDED'},
      });
    }
    return http.Response('{}', 404);
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Server server, {
  String? scanned,
}) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final tp = ThemeProvider();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        apiClientProvider.overrideWithValue(ApiClient(client: server.client)),
      ],
      child: MaterialApp(
        home: PortalCompanionScreen(readOneCode: (_) async => scanned),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
  });

  test('a pairing code is the portal link or the bare token, nothing else', () {
    expect(isPairingCode('azaman://pair/$_token'), isTrue);
    expect(isPairingCode(_token), isTrue);
    expect(isPairingCode('https://azaman.app/t/abc'), isFalse);
    expect(isPairingCode('azaman://pair/short'), isFalse);
    expect(isPairingCode('6034000123456'), isFalse);
  });

  testWidgets('scan the code, paired, send codes, end', (tester) async {
    final server = _Server();
    await _pump(tester, server, scanned: 'azaman://pair/$_token');
    expect(find.byKey(const Key('companion-unpaired')), findsOneWidget);

    await tester.tap(find.byKey(const Key('companion-pair')));
    await _settle(tester);
    expect(server.calls, contains('POST /devices/pairings/claim'));
    expect(server.bodies.last['code'], 'azaman://pair/$_token');
    expect(find.byKey(const Key('companion-paired')), findsOneWidget);
    expect(find.text('Front counter'), findsOneWidget);
    expect(find.textContaining('Chop Bar'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('companion-type')),
      '6034000123456',
    );
    await tester.tap(find.byKey(const Key('companion-send')));
    await _settle(tester);
    expect(server.calls, contains('POST /devices/pairings/p1/scan'));
    expect(server.bodies.last, {
      'kind': 'BARCODE',
      'value': '6034000123456',
      'requireReceipt': true,
    });
    expect(
      find.byKey(const Key('companion-sent-6034000123456')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('companion-end')));
    await _settle(tester);
    expect(server.calls, contains('POST /devices/pairings/p1/leave'));
    expect(find.byKey(const Key('companion-unpaired')), findsOneWidget);
  });

  testWidgets('an already paired phone opens paired', (tester) async {
    final server = _Server()
      ..pairing = {
        'id': 'p9',
        'label': 'Till 2',
        'status': 'PAIRED',
        'endsAt': '2026-12-08T22:00:00.000Z',
        'business': {'id': 'bp-1', 'name': 'Chop Bar'},
      };
    await _pump(tester, server);
    expect(find.text('Till 2'), findsOneWidget);
    expect(find.byKey(const Key('companion-scan')), findsOneWidget);
  });

  testWidgets(
    'a wrong code is refused here; the server\'s refusal reads plainly',
    (tester) async {
      final server = _Server();
      await _pump(tester, server, scanned: 'https://azaman.app/t/table-1');
      await tester.tap(find.byKey(const Key('companion-pair')));
      await _settle(tester);
      expect(server.calls.where((c) => c.startsWith('POST')), isEmpty);
      expect(find.textContaining('not a portal pairing code'), findsOneWidget);
    },
  );

  testWidgets('an expired code reads plainly', (tester) async {
    final late = _Server()..refuse = 'PAIRING_EXPIRED';
    await _pump(tester, late, scanned: _token);
    await tester.tap(find.byKey(const Key('companion-pair')));
    await _settle(tester);
    expect(
      find.text(
        'That code has expired or was already used. Show a new code on the portal.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('companion-unpaired')), findsOneWidget);
  });

  const paired = {'id': 'p1', 'status': 'PAIRED', 'label': 'Till 1'};
  final input = find.byKey(const Key('companion-type'));
  final send = find.byKey(const Key('companion-send'));

  test(
    'stationary codes never repeat and uncertain delivery pauses the camera',
    () {
      final gate = CompanionScanGate();
      expect(gate.begin('a'), isTrue);
      gate.rearm();
      expect(gate.begin('b'), isFalse);
      gate.finish(true);
      expect(gate.begin('a'), isFalse);
      expect(gate.begin('b'), isTrue);
      gate.finish(false);
      expect(gate.begin('c'), isFalse);
      expect(gate.begin('b'), isFalse);
      gate.rearm();
      expect(gate.begin('b'), isTrue);
    },
  );

  testWidgets('legacy relay success and lost receipts preserve manual codes', (
    t,
  ) async {
    final server = _Server()
      ..pairing = paired
      ..receipt = false;
    await _pump(t, server);
    await t.enterText(input, '678');
    await t.tap(send);
    await _settle(t);
    expect(find.byKey(const Key('companion-sent-678')), findsNothing);
    expect(t.widget<TextField>(input).controller!.text, '678');
    server.refuse = 'SCAN_UNCONFIRMED';
    await t.pump(const Duration(seconds: 6));
    await t.tap(send);
    await _settle(t);
    expect(
      find.textContaining('Check the portal before scanning again'),
      findsOneWidget,
    );
    expect(server.calls.where((c) => c.endsWith('/scan')), hasLength(2));
    expect(t.widget<TextField>(input).controller!.text, '678');
  });

  testWidgets('a 200 without delivery cannot clear the draft or count a scan', (
    t,
  ) async {
    final server = _Server()
      ..pairing = paired
      ..delivered = false;
    await _pump(t, server);
    await t.enterText(input, '123');
    await t.tap(send);
    await _settle(t);
    expect(find.byKey(const Key('companion-sent-123')), findsNothing);
    expect(t.widget<TextField>(input).controller!.text, '123');
    expect(find.textContaining('Delivery was not confirmed'), findsOneWidget);
  });

  testWidgets('duplicate taps send once and a late reply preserves new text', (
    t,
  ) async {
    final server = _Server()
      ..pairing = paired
      ..wait = Completer<void>();
    await _pump(t, server);
    await t.enterText(input, '123');
    await t.tap(send);
    await t.tap(send);
    await t.enterText(input, '456');
    await _settle(t);
    expect(server.calls.where((path) => path.endsWith('/scan')), hasLength(1));
    server.wait!.complete();
    await _settle(t);
    expect(t.widget<TextField>(input).controller!.text, '456');
    expect(find.byKey(const Key('companion-sent-123')), findsOneWidget);
  });

  testWidgets(
    'resume clears codes on replacement and ignores an old scan receipt',
    (t) async {
      final server = _Server()..pairing = paired;
      await _pump(t, server);
      await t.enterText(input, '123');
      await t.tap(send);
      await _settle(t);
      expect(find.byKey(const Key('companion-sent-123')), findsOneWidget);
      server.wait = Completer<void>();
      await t.enterText(input, '456');
      await t.tap(send);
      await _settle(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      server.pairing = {...paired, 'id': 'p2', 'label': 'Till 2'};
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(t);
      server.wait!.complete();
      await _settle(t);
      expect(find.text('Till 2'), findsOneWidget);
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
      expect(find.byKey(const Key('companion-sent-123')), findsNothing);
      expect(find.byKey(const Key('companion-sent-456')), findsNothing);
    },
  );

  testWidgets('a leave receipt for another pairing is not confirmation', (
    t,
  ) async {
    final server = _Server()
      ..pairing = paired
      ..wrongLeave = true;
    await _pump(t, server);
    await t.tap(find.byKey(const Key('companion-end')));
    await _settle(t);
    expect(find.byKey(const Key('companion-paired')), findsOneWidget);
  });

  testWidgets(
    'an unavailable pairing read offers a check instead of a new pairing',
    (t) async {
      final server = _Server()
        ..pairing = paired
        ..offline = true;
      await _pump(t, server);
      expect(find.byKey(const Key('companion-unpaired')), findsNothing);
      server.offline = false;
      await t.tap(find.text('Check pairing'));
      await _settle(t);
      expect(find.text('Till 1'), findsOneWidget);
      expect(server.calls.where((path) => path.startsWith('POST')), isEmpty);
    },
  );

  testWidgets('portal revocation is noticed on resume without sending a scan', (
    t,
  ) async {
    final server = _Server()..pairing = paired;
    await _pump(t, server);
    await t.enterText(input, 'previous customer');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    server.pairing = null;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(t);
    expect(find.byKey(const Key('companion-unpaired')), findsOneWidget);
    expect(server.calls.where((path) => path.startsWith('POST')), isEmpty);
    expect(find.text('previous customer'), findsNothing);
  });

  testWidgets('an incomplete active pairing cannot send scans', (t) async {
    final server = _Server()..pairing = {'status': 'PAIRED'};
    await _pump(t, server);
    expect(find.text('Check pairing'), findsOneWidget);
    expect(send, findsNothing);
  });

  testWidgets('an ended pairing goes back to unpaired when a send is refused', (
    tester,
  ) async {
    final server = _Server()
      ..pairing = {'id': 'p9', 'label': 'Till 2', 'status': 'PAIRED'};
    await _pump(tester, server);
    server.refuse = 'PAIRING_ENDED';
    await tester.enterText(
      find.byKey(const Key('companion-type')),
      'AZM-PAY-1',
    );
    await tester.tap(find.byKey(const Key('companion-send')));
    await _settle(tester);
    expect(
      find.text(
        'This phone is no longer paired. Pair it again from the portal.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('companion-unpaired')), findsOneWidget);
  });
}
