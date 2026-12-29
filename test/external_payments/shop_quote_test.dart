import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:azaman/external_payments/external_payments_api.dart';
import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'external_payments_api_test.dart' show paymentRecord, response;

void main() {
  ShopQuote offer(Map<String, dynamic> changes) => ShopQuote.fromResponse({
    'orderRef': 'A1',
    'title': 'Shirt',
    'quote': {
      'version': 3,
      'original': '45.00',
      'total': '35.99',
      'discount': '9.01',
      'expiresAt': DateTime.now()
          .toUtc()
          .add(const Duration(hours: 2))
          .toIso8601String(),
      'status': 'SENT',
      ...changes,
    },
  }, orderId: 'record-1');

  test('inconsistent prices cannot be presented as an offer', () {
    for (final changes in [
      {'version': 0},
      {'discount': '9.00'},
      {'total': '35.991'},
      {'total': '0.00', 'discount': '45.00'},
      {'total': '-1.00', 'discount': '46.00'},
      {'total': '47.00', 'discount': '-2.00'},
    ]) {
      expect(() => offer(changes), throwsFormatException);
    }
  });

  test('expired and cross-order offers never send a decision', () async {
    var writes = 0;
    final api = ExternalPaymentsApi(
      shop: true,
      client: ApiClient(
        client: MockClient((request) async {
          writes++;
          return response({'success': true});
        }),
      ),
    );
    await expectLater(
      api.decideQuote('other', offer({}), accept: true),
      throwsStateError,
    );
    await expectLater(
      api.decideQuote(
        'record-1',
        offer({'expiresAt': '2000-01-01T00:00:00Z'}),
        accept: false,
      ),
      throwsStateError,
    );
    expect(writes, 0);
  });

  for (final mode in [
    'accept',
    'decline',
    'stale',
    'expired',
    'pending',
    'duringConfirm',
    'otherOrder',
    'otherPrice',
    'otherReference',
    'replayedOffer',
    'lostAccept',
    'lostDecline',
    'lostThenRetry',
    'lostOtherPrice',
    'lostThenSent',
    'replayedDecline',
    'updatedAfterDecline',
    'changedOutlet',
    'staleThenRetry',
    'rapidOpen',
  ]) {
    testWidgets(
      'Shop quote $mode uses only the displayed version and reloads the order',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-token'});
        final writes = <Object>[];
        final destinations = <String>[];
        var reads = 0;
        final expires = DateTime.now()
            .toUtc()
            .add(
              mode == 'duringConfirm'
                  ? const Duration(minutes: 1)
                  : const Duration(hours: 12),
            )
            .toIso8601String();
        final decline = const {
          'decline',
          'lostDecline',
          'replayedDecline',
          'updatedAfterDecline',
        }.contains(mode);
        final api = ExternalPaymentsApi(
          shop: true,
          client: ApiClient(
            client: MockClient((r) async {
              if (r.method == 'POST') {
                destinations.add(r.url.path);
                writes.add(jsonDecode(r.body));
                if (mode.startsWith('lost')) {
                  return response({
                    'success': false,
                    'message': 'Gateway timeout',
                  }, 504);
                }
                if (mode.startsWith('stale')) {
                  return response({
                    'success': false,
                    'message': 'changed',
                  }, 409);
                }
                return response({
                  'success': true,
                  'version': 3,
                  'decision': decline ? 'DECLINED' : 'ACCEPTED',
                });
              }
              reads++;
              if (mode == 'lostThenRetry' && reads == 2) {
                return response({
                  'success': false,
                  'message': 'Not reachable',
                }, 503);
              }
              if (writes.isNotEmpty &&
                  const [
                    'accept',
                    'lostAccept',
                    'lostThenRetry',
                    'lostOtherPrice',
                    'otherOrder',
                    'otherPrice',
                    'otherReference',
                  ].contains(mode)) {
                return response({
                  'success': true,
                  'record': {
                    ...paymentRecord(),
                    if (mode == 'otherOrder') 'id': 'record-2',
                    'description': mode == 'otherReference' ? 'A2' : 'A1',
                    'kind': 'SHOP',
                    'amount': mode == 'otherPrice' || mode == 'lostOtherPrice'
                        ? '36.00'
                        : '35.99',
                    'revision': 'rev',
                    'destination': {
                      'channel': 'MOMO',
                      'accountName': 'North',
                      'accountNumber': '0540000000',
                      'provider': 'Provider',
                    },
                  },
                });
              }
              return response({
                'success': true,
                'waiting': true,
                'orderRef': 'A1',
                'title': 'Shirt',
                'quote': {
                  'version': mode == 'updatedAfterDecline' && writes.isNotEmpty
                      ? 4
                      : 3,
                  'original': '45.00',
                  'total': '35.99',
                  'discount': '9.01',
                  'expiresAt': expires,
                  'outlet': mode == 'changedOutlet' && writes.isNotEmpty
                      ? 'east'
                      : 'west',
                  'status': mode == 'expired'
                      ? 'EXPIRED'
                      : writes.isEmpty ||
                            const {
                              'replayedOffer',
                              'lostThenSent',
                              'replayedDecline',
                              'updatedAfterDecline',
                              'staleThenRetry',
                            }.contains(mode)
                      ? 'SENT'
                      : decline
                      ? 'DECLINED'
                      : 'ACCEPTED',
                },
              });
            }),
          ),
        );
        final access = MoneyAccessController();
        access.finishUnlock(access.beginUnlock());
        t.view.physicalSize = const Size(360, 640);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          ProviderScope(
            overrides: [moneyAccessProvider.overrideWith((ref) => access)],
            child: MaterialApp(
              home: Scaffold(
                body: ShopReceiptButton(orderId: 'record-1', api: api),
              ),
            ),
          ),
        );
        Future<void> tap(String text) async {
          final target = find.text(text);
          await Scrollable.ensureVisible(t.element(target), alignment: .5);
          await t.pumpAndSettle();
          await t.tap(target);
          await t.pumpAndSettle();
        }

        await tap('Quote and payment details');
        expect(find.textContaining('9.01'), findsOneWidget);
        final price = t.element(find.text('New total'));
        final ink = DefaultTextStyle.of(price).style.color!;
        final background = t
            .widget<Material>(
              find
                  .ancestor(
                    of: find.text('New total'),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .color!;
        expect(
          ThemeData.estimateBrightnessForColor(ink),
          isNot(ThemeData.estimateBrightnessForColor(background)),
        );
        expect(find.text('Receiving details'), findsNothing);
        if (mode == 'expired') {
          expect(find.text('Accept updated quote'), findsNothing);
          expect(writes, isEmpty);
          return;
        }
        if (mode == 'rapidOpen') {
          await Scrollable.ensureVisible(
            t.element(find.text('Accept updated quote')),
            alignment: .5,
          );
          await t.pumpAndSettle();
          final answer = t
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Accept updated quote'),
              )
              .onPressed!;
          answer();
          answer();
          await t.pumpAndSettle();
          expect(find.text('Accept quote'), findsOneWidget);
        } else {
          await tap(decline ? 'Decline quote' : 'Accept updated quote');
        }
        expect(writes, isEmpty);
        if (mode == 'duringConfirm') {
          await t.pump(const Duration(minutes: 2));
          await tap('Accept quote');
          expect(writes, isEmpty);
          expect(find.textContaining('Quote expired'), findsOneWidget);
          expect(find.text('Accept updated quote'), findsNothing);
          return;
        }
        await tap(decline ? 'Decline offer' : 'Accept quote');
        expect(destinations, [
          '/api/external-payments/shop/orders/record-1/quote/decision',
        ]);
        expect(writes, [
          {'version': 3, 'decision': decline ? 'DECLINED' : 'ACCEPTED'},
        ]);
        expect(reads, mode.startsWith('stale') ? 1 : 2);
        expect(
          find.text('Receiving details'),
          mode == 'accept' || mode == 'lostAccept'
              ? findsOneWidget
              : findsNothing,
        );
        if (mode.startsWith('other') || mode == 'replayedOffer') {
          expect(find.text('Retry'), findsOneWidget);
          expect(find.text('Accept updated quote'), findsNothing);
          expect(find.text('Upload receipt'), findsNothing);
        }
        if (mode == 'stale') {
          expect(find.textContaining('changed or expired'), findsOneWidget);
        }
        if (mode == 'pending' || mode == 'rapidOpen') {
          expect(find.textContaining('Price accepted'), findsOneWidget);
        }
        if (mode == 'lostThenRetry') {
          await tap('Retry');
          expect(reads, 3);
          expect(find.text('Receiving details'), findsOneWidget);
          expect(writes, hasLength(1));
        }
        if (mode == 'staleThenRetry') {
          await tap('Retry');
          expect(reads, 2);
          expect(find.text('Accept updated quote'), findsNothing);
          expect(writes, hasLength(1));
        }
        if (const {
          'changedOutlet',
          'lostOtherPrice',
          'replayedDecline',
          'lostThenSent',
        }.contains(mode)) {
          expect(find.text('Retry'), findsOneWidget);
          expect(find.text('Accept updated quote'), findsNothing);
          expect(find.text('Upload receipt'), findsNothing);
          await tap('Retry');
          expect(reads, 3);
          expect(writes, hasLength(1));
          expect(
            find.text('Accept updated quote'),
            mode == 'lostThenSent' ? findsOneWidget : findsNothing,
          );
        }
        if (mode == 'updatedAfterDecline') {
          expect(find.textContaining('Quote 4'), findsOneWidget);
          expect(find.text('Accept updated quote'), findsOneWidget);
        }
        if (mode == 'decline' || mode == 'lostDecline') {
          expect(find.textContaining('Quote declined'), findsOneWidget);
        }
      },
    );
  }
}
