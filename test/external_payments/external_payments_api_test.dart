import 'package:azaman/services/owner_proof_data.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:azaman/external_payments/external_payments_api.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

PaymentJson paymentRecord({
  String role = 'PAYER',
  String status = 'AWAITING_PROOF',
  int version = 1,
}) => {
  'id': 'record-1',
  'friendshipId': 'friend-1',
  'kind': 'SEND',
  'amount': '12.00',
  'description': 'Lunch',
  'otherName': 'Ama',
  'role': role,
  'status': status,
  'version': version,
  'createdAt': '2026-12-20T12:00:00Z',
  'updatedAt': '2026-12-20T12:10:00Z',
};

http.Response response(PaymentJson body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final receiptFixture = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () =>
        FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-token'}),
  );

  test(
    'shop details wait for both gates and bind the approved revision',
    () async {
      var waiting = true;
      final api = ExternalPaymentsApi(
        shop: true,
        client: ApiClient(
          client: MockClient((r) async {
            expect(r.url.path, '/api/external-payments/shop/orders/record-1');
            if (waiting) return response({'success': true, 'waiting': true});
            final record = paymentRecord()..remove('friendshipId');
            return response({
              'success': true,
              'record': {
                ...record,
                'kind': 'SHOP',
                'revision': 'v1',
                'destination': {
                  'channel': 'MOMO',
                  'accountNumber': '0540000000',
                  'accountName': 'Shop',
                  'provider': 'Provider',
                },
              },
            });
          }),
        ),
      );
      await expectLater(
        api.detail('record-1'),
        throwsA(isA<ShopPaymentPending>()),
      );
      waiting = false;
      final record = await api.detail('record-1');
      expect(record.revision, 'v1');
      expect(record.destination?.accountNumber, '0540000000');
    },
  );

  test(
    'a Shop confirmation carries the account check or is not sent',
    () async {
      final bodies = <Object?>[];
      final api = ExternalPaymentsApi(
        shop: true,
        client: ApiClient(
          client: MockClient((request) async {
            expect(
              request.url.path,
              '/api/external-payments/shop/orders/record-1/review',
            );
            bodies.add(jsonDecode(request.body));
            return response({
              'success': true,
              'record': paymentRecord(
                role: 'RECIPIENT',
                status: 'RECIPIENT_CONFIRMED',
                version: 3,
              ),
            });
          }),
        ),
      );
      final record = ExternalPayment.fromJson(
        paymentRecord(
          role: 'RECIPIENT',
          status: 'AWAITING_RECIPIENT',
          version: 2,
        ),
      );
      await expectLater(api.confirm(record, '12.00'), throwsStateError);
      expect(bodies, isEmpty);
      await api.confirm(record, '12.00', checkedExternally: true);
      expect(bodies, [
        {
          'version': 2,
          'type': 'CONFIRM',
          'received': '12.00',
          'checkedExternally': true,
        },
      ]);
    },
  );

  test('sends the encoded list filters and parses the server cursor', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/external-payments');
      expect(request.url.queryParameters, {
        'friendshipId': 'friend & id',
        'cursor': '42',
      });
      expect(request.headers['authorization'], 'Bearer test-token');
      return response({
        'success': true,
        'records': [paymentRecord()],
        'nextCursor': '30',
      });
    });
    final page = await ExternalPaymentsApi(
      client: ApiClient(client: client),
    ).list(friendshipId: 'friend & id', cursor: '42');
    expect(page.records.single.canUpload, isTrue);
    expect(page.records.single.destination, isNull);
    expect(page.nextCursor, '30');
  });

  test('loads a missing method and saves account numbers as strings', () async {
    final api = ExternalPaymentsApi(
      client: ApiClient(
        client: MockClient((request) async {
          expect(request.url.path, '/api/external-payments/method');
          if (request.method == 'GET') {
            return response({'success': true, 'method': null});
          }
          expect(request.method, 'PUT');
          final body = jsonDecode(request.body);
          expect(body, {
            'ssoProvider': 'google',
            'ssoIdToken': 'fresh-token',
            'totpToken': '123456',
            'channel': 'MOMO',
            'provider': 'Provider',
            'accountName': 'Test Name',
            'accountNumber': '0241234567',
          });
          return response({'success': true, 'method': body});
        }),
      ),
    );
    expect(await api.method(), isNull);
    final saved = await api.saveMethod(
      const ReceivingMethod(
        channel: 'MOMO',
        provider: 'Provider',
        accountName: 'Test Name',
        accountNumber: '0241234567',
      ),
      const OwnerProof(
        provider: (provider: 'google', idToken: 'fresh-token'),
        code: '123456',
      ),
    );
    expect(saved.accountNumber, '0241234567');
  });

  test('sends exact review payloads and rejects a failed envelope', () async {
    final bodies = <Object?>[];
    final api = ExternalPaymentsApi(
      client: ApiClient(
        client: MockClient((request) async {
          expect(request.url.path, '/api/external-payments/record-1/review');
          bodies.add(jsonDecode(request.body));
          return response({
            'success': false,
            'message': 'Review failed',
            'code': 'STALE',
          });
        }),
      ),
    );
    final record = ExternalPayment.fromJson(
      paymentRecord(
        role: 'RECIPIENT',
        status: 'AWAITING_RECIPIENT',
        version: 2,
      ),
    );
    final stale = throwsA(
      isA<ApiException>().having((error) => error.code, 'code', 'STALE'),
    );
    await expectLater(api.confirm(record, '12.00'), stale);
    await expectLater(
      api.dispute(record, reason: 'LESS', received: '10.00', note: 'omitted'),
      stale,
    );
    await expectLater(
      api.dispute(record, reason: 'OTHER', note: 'Wrong sender'),
      stale,
    );
    await expectLater(
      api.dispute(record, reason: 'NOT_RECEIVED', received: '1.00'),
      stale,
    );
    expect(bodies, [
      {'version': 2, 'type': 'CONFIRM', 'received': '12.00'},
      {'version': 2, 'type': 'DISPUTE', 'reason': 'LESS', 'received': '10.00'},
      {
        'version': 2,
        'type': 'DISPUTE',
        'reason': 'OTHER',
        'note': 'Wrong sender',
      },
      {'version': 2, 'type': 'DISPUTE', 'reason': 'NOT_RECEIVED'},
    ]);
  });

  test(
    'uploads private multipart evidence and fetches raw authenticated bytes',
    () async {
      final wire = MockClient((request) async {
        expect(request.url.path, '/api/external-payments/record-1/proof');
        expect(request.headers['authorization'], 'Bearer test-token');
        if (request.method == 'GET') {
          expect(request.headers['cache-control'], 'no-store');
          return http.Response.bytes(
            receiptFixture,
            200,
            headers: {'content-type': 'image/png'},
          );
        }
        expect(request.method, 'POST');
        expect(request.followRedirects, isFalse);
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data; boundary='),
        );
        final body = latin1.decode(request.bodyBytes);
        for (final field in {
          'version': '1',
          'amount': '12.00',
          'sender': 'Test Sender',
          'reference': 'TX-example',
          'paidAt': '2026-12-20T12:00:00.000Z',
        }.entries) {
          expect(
            body,
            contains('name="${field.key}"\r\n\r\n${field.value}\r\n'),
          );
        }
        expect(body, contains('name="receipt"; filename="receipt.png"'));
        expect(body, contains('content-type: image/png'));
        expect(body, contains(latin1.decode(receiptFixture)));
        return response({
          'success': true,
          'record': paymentRecord(status: 'AWAITING_RECIPIENT', version: 2),
        });
      });
      final api = ExternalPaymentsApi(client: ApiClient(client: wire));
      await http.runWithClient(() async {
        final record = await api.uploadProof(
          ExternalPayment.fromJson(paymentRecord()),
          receipt: receiptFixture,
          amount: '12.00',
          sender: 'Test Sender',
          reference: 'TX-example',
          paidAt: DateTime.utc(2026, 12, 20, 12),
        );
        expect(record.status, 'AWAITING_RECIPIENT');
        expect(await api.receipt(record.id), receiptFixture);
      }, () => wire);
    },
  );

  test('rejects oversized and unsupported receipt files', () {
    expect(
      receiptSubtype(Uint8List.fromList([0x25, 0x50, 0x44, 0x46])),
      isNull,
    );
    final oversized = Uint8List(receiptByteLimit + 1)
      ..setAll(0, receiptFixture);
    expect(receiptSubtype(oversized), isNull);
  });
}
