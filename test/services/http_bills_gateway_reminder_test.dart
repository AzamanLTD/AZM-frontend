// The member's own due-day reminder on saved bills.
//
// The backend publishes `dueReminder: { dayOfMonth, source: "MEMBER" }` or
// null. The gateway reads only that source, sends the day on save and PATCH,
// and treats a server that did not keep the day as a failure, not a success.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/bills/bills_gateway.dart';
import 'package:azaman/services/bills/http_bills_gateway.dart';

class _Api extends ApiClient {
  _Api(this.routes);

  final Map<String, http.Response Function(Map<String, dynamic>? body)> routes;
  final List<String> calls = <String>[];

  /// Bodies of the writes only (POST and PATCH), in order.
  final List<Map<String, dynamic>?> bodies = <Map<String, dynamic>?>[];

  http.Response _answer(String key, Map<String, dynamic>? body) {
    calls.add(key);
    if (!key.startsWith('GET ')) bodies.add(body);
    final handler = routes[key];
    final response = handler == null
        ? http.Response(jsonEncode({'code': 'NOT_FOUND'}), 404)
        : handler(body);
    if (response.statusCode >= 400) {
      final decoded = jsonDecode(response.body);
      throw ApiException(
        message: decoded['message']?.toString() ?? 'Request failed.',
        statusCode: response.statusCode,
        code: decoded['code']?.toString(),
        body: decoded is Map<String, dynamic> ? decoded : null,
      );
    }
    return response;
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => _answer('GET $endpoint', null);

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async => _answer('POST $endpoint', body);

  @override
  Future<http.Response> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => _answer('PATCH $endpoint', body);
}

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _templates() => {
  'success': true,
  'data': {
    'schemaVersion': '1',
    'paymentsEnabled': false,
    'categories': [
      {
        'code': 'ELECTRICITY',
        'label': 'Electricity',
        'services': [
          {
            'serviceCode': 'ECG_PREPAID',
            'providerCode': 'ECG',
            'label': 'ECG prepaid',
            'identityField': 'meterNumber',
            'capabilities': {
              'saveAccount': true,
              'lookupAccount': false,
              'quote': false,
              'payment': false,
            },
            'fields': [
              {
                'key': 'meterNumber',
                'label': 'Meter number',
                'type': 'identifier',
                'required': true,
              },
            ],
          },
        ],
      },
    ],
  },
};

Map<String, dynamic> _account({Object? dueReminder}) => {
  'id': 'acct_1',
  'serviceCode': 'ECG_PREPAID',
  'providerCode': 'ECG',
  'categoryCode': 'ELECTRICITY',
  'label': 'ECG prepaid',
  'nickname': 'Home',
  'accountMask': '•••• 4321',
  'verificationStatus': 'UNVERIFIED',
  'isPrimary': false,
  'dueReminder': dueReminder,
  'capabilities': {
    'saveAccount': true,
    'lookupAccount': false,
    'quote': false,
    'payment': false,
  },
};

Map<String, dynamic> _list(Object? dueReminder) => {
  'success': true,
  'data': {
    'accounts': [_account(dueReminder: dueReminder)],
  },
};

void main() {
  group('reading dueReminder', () {
    test('a MEMBER reminder is carried on the saved bill', () async {
      final api = _Api({
        'GET /bills/service-templates': (_) => _json(_templates()),
        'GET /bills/saved-accounts': (_) =>
            _json(_list({'dayOfMonth': 15, 'source': 'MEMBER'})),
      });
      final [bill] = await HttpBillsGateway(api).savedAccounts();
      expect(bill.reminderDayOfMonth, 15);
    });

    test('null, a missing source, another source or a bad day is dropped', () {
      for (final raw in <Object?>[
        null,
        {'dayOfMonth': 15},
        {'dayOfMonth': 15, 'source': 'PROVIDER'},
        {'dayOfMonth': 0, 'source': 'MEMBER'},
        {'dayOfMonth': 32, 'source': 'MEMBER'},
        {'dayOfMonth': 15.5, 'source': 'MEMBER'},
        {'dayOfMonth': '15', 'source': 'MEMBER'},
        'MEMBER',
      ]) {
        expect(
          SavedServiceAccount.memberReminderDay(raw),
          isNull,
          reason: '$raw must not become a due day',
        );
      }
    });

    test('an older server with no dueReminder field reads as no reminder', () {
      final raw = _account()..remove('dueReminder');
      expect(SavedServiceAccount.fromJson(raw)!.reminderDayOfMonth, isNull);
    });
  });

  group('writing the reminder', () {
    test('save sends the day only when the member chose one', () async {
      final api = _Api({
        'GET /bills/service-templates': (_) => _json(_templates()),
        'POST /bills/saved-accounts': (body) => _json({
          'success': true,
          'data': {
            'account': _account(
              dueReminder: body!['reminderDayOfMonth'] == null
                  ? null
                  : {
                      'dayOfMonth': body['reminderDayOfMonth'],
                      'source': 'MEMBER',
                    },
            ),
          },
        }, 201),
      });
      final gateway = HttpBillsGateway(api);

      final plain = await gateway.saveAccount(
        billerId: 'ECG_PREPAID:ECG',
        identifier: '1234567890',
      );
      expect(api.bodies.last!.containsKey('reminderDayOfMonth'), isFalse);
      expect(plain.reminderDayOfMonth, isNull);

      final reminded = await gateway.saveAccount(
        billerId: 'ECG_PREPAID:ECG',
        identifier: '1234567890',
        reminderDayOfMonth: 20,
      );
      expect(api.bodies.last!['reminderDayOfMonth'], 20);
      expect(reminded.reminderDayOfMonth, 20);
    });

    test(
      'setDueReminder PATCHes the day and returns the server\'s copy',
      () async {
        final api = _Api({
          'GET /bills/service-templates': (_) => _json(_templates()),
          'PATCH /bills/saved-accounts/acct_1': (body) => _json({
            'success': true,
            'data': {
              'account': _account(
                dueReminder: body!['reminderDayOfMonth'] == null
                    ? null
                    : {
                        'dayOfMonth': body['reminderDayOfMonth'],
                        'source': 'MEMBER',
                      },
              ),
            },
          }),
        });
        final gateway = HttpBillsGateway(api);

        final set = await gateway.setDueReminder(
          accountId: 'acct_1',
          dayOfMonth: 9,
        );
        expect(api.bodies.last, {'reminderDayOfMonth': 9});
        expect(set.reminderDayOfMonth, 9);

        final cleared = await gateway.setDueReminder(
          accountId: 'acct_1',
          dayOfMonth: null,
        );
        expect(api.bodies.last, {'reminderDayOfMonth': null});
        expect(cleared.reminderDayOfMonth, isNull);
      },
    );

    test(
      'a server that did not keep the day is a failure, not "saved"',
      () async {
        final api = _Api({
          'GET /bills/service-templates': (_) => _json(_templates()),
          // An older backend answers with the account but no reminder.
          'PATCH /bills/saved-accounts/acct_1': (_) => _json({
            'success': true,
            'data': {'account': _account()},
          }),
        });
        await expectLater(
          HttpBillsGateway(
            api,
          ).setDueReminder(accountId: 'acct_1', dayOfMonth: 9),
          throwsA(isA<BillsUnavailableException>()),
        );
      },
    );

    test('a refused day surfaces the server\'s reason', () async {
      final api = _Api({
        'PATCH /bills/saved-accounts/acct_1': (_) => _json({
          'success': false,
          'code': 'INVALID_REMINDER_DAY',
          'message':
              'reminderDayOfMonth must be a whole number from 1 to 31, or null.',
        }, 400),
      });
      await expectLater(
        HttpBillsGateway(
          api,
        ).setDueReminder(accountId: 'acct_1', dayOfMonth: 9),
        throwsA(
          isA<BillsUnavailableException>().having(
            (e) => e.message,
            'message',
            contains('1 to 31'),
          ),
        ),
      );
    });

    test('an impossible day never reaches the network', () async {
      final api = _Api({});
      await expectLater(
        HttpBillsGateway(
          api,
        ).setDueReminder(accountId: 'acct_1', dayOfMonth: 0),
        throwsA(isA<BillsUnavailableException>()),
      );
      expect(api.calls, isEmpty);
    });
  });
}
