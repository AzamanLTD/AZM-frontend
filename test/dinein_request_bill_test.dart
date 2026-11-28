// "Request bill" on an open dine-in tab: the app posts the request, reloads
// the tab, and the tab shows when the customer asked (billRequestedAt). A
// refusal (the bill is ready, the tab closed) comes back as the server's words.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _tab({String status = 'OPEN', String? billRequestedAt}) => {
  'id': 't-1',
  'status': status,
  'openedAt': '2026-12-01T12:00:00Z',
  'currency': 'GHS',
  'subtotalGhs': '40.00',
  'taxTotalGhs': '0.00',
  'tipGhs': '0.00',
  'grandTotalGhs': '40.00',
  'subtotalUsdc': '0',
  'taxTotalUsdc': '0',
  'tipUsdc': '0',
  'grandTotalUsdc': '0',
  'businessProfile': {'id': 'bp-1', 'bizId': 'BIZ-1', 'businessName': 'Chop Bar'},
  'items': [],
  'billRequestedAt': ?billRequestedAt,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
  });

  test('the tab reads when the customer asked for the bill', () {
    expect(DineInTab.fromJson(_tab()).billRequestedAt, isNull);
    expect(
      DineInTab.fromJson(_tab(billRequestedAt: '2026-12-01T12:40:00Z')).billRequestedAt,
      DateTime.utc(2026, 12, 1, 12, 40),
    );
  });

  test('asking posts once, then the reloaded tab shows it was asked', () async {
    final posted = <String>[];
    var asked = false;
    final client = MockClient((req) async {
      if (req.method == 'POST') {
        posted.add(req.url.path);
        asked = true;
        return _json(200, {'success': true, 'requestedAt': '2026-12-01T12:40:00Z', 'alreadyRequested': false});
      }
      return _json(200, {'tab': _tab(billRequestedAt: asked ? '2026-12-01T12:40:00Z' : null)});
    });
    final n = DineInTabNotifier(ApiClient(client: client), SocketService.instance, 't-1');
    await n.loadTab('t-1');
    expect(n.state.valueOrNull?.billRequestedAt, isNull);
    final refused = await n.requestBill('t-1');
    expect(refused, isNull);
    expect(posted.single, endsWith('/dine-in/tabs/t-1/request-bill'));
    expect(n.state.valueOrNull?.billRequestedAt, isNotNull);
  });

  test('a ready bill answers in the server\'s words', () async {
    final client = MockClient((req) async {
      if (req.method == 'POST') {
        return _json(409, {'success': false, 'code': 'BILL_READY', 'message': 'Your bill is ready. You can pay it now.'});
      }
      return _json(200, {'tab': _tab(status: 'FINALIZED')});
    });
    final n = DineInTabNotifier(ApiClient(client: client), SocketService.instance, 't-1');
    await n.loadTab('t-1');
    expect(await n.requestBill('t-1'), 'Your bill is ready. You can pay it now.');
    expect(n.state.valueOrNull?.status, 'FINALIZED');
  });
}
