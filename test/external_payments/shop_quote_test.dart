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
  for (final mode in ['accept', 'decline', 'stale', 'expired', 'pending']) {
    testWidgets(
      'Shop quote $mode uses only the displayed version and reloads the order',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-token'});
        final writes = <Object>[];
        var reads = 0;
        final api = ExternalPaymentsApi(
          shop: true,
          client: ApiClient(
            client: MockClient((r) async {
              if (r.method == 'POST') {
                expect(
                  r.url.path,
                  '/api/external-payments/shop/orders/record-1/quote/decision',
                );
                writes.add(jsonDecode(r.body));
                if (mode == 'stale') {
                  return response({
                    'success': false,
                    'message': 'changed',
                  }, 409);
                }
                return response({
                  'success': true,
                  'version': 3,
                  'decision': mode == 'decline' ? 'DECLINED' : 'ACCEPTED',
                });
              }
              reads++;
              if (writes.isNotEmpty && mode == 'accept') {
                return response({
                  'success': true,
                  'record': {
                    ...paymentRecord(),
                    'description': 'A1',
                    'kind': 'SHOP',
                    'amount': '35.99',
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
                  'version': 3,
                  'original': '45.00',
                  'total': '35.99',
                  'discount': '9.01',
                  'expiresAt': '2030-01-02T12:00:00Z',
                  'status': mode == 'expired'
                      ? 'EXPIRED'
                      : writes.isEmpty
                      ? 'SENT'
                      : mode == 'decline'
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
        final decline = mode == 'decline';
        await tap(decline ? 'Decline quote' : 'Accept updated quote');
        expect(writes, isEmpty);
        await tap(decline ? 'Decline offer' : 'Accept quote');
        expect(writes, [
          {'version': 3, 'decision': decline ? 'DECLINED' : 'ACCEPTED'},
        ]);
        expect(reads, mode == 'stale' ? 1 : 2);
        expect(
          find.text('Receiving details'),
          mode == 'accept' ? findsOneWidget : findsNothing,
        );
        if (mode == 'stale') {
          expect(find.textContaining('changed or expired'), findsOneWidget);
        }
        if (mode == 'pending') {
          expect(find.textContaining('Price accepted'), findsOneWidget);
        }
        if (decline) {
          expect(find.textContaining('Quote declined'), findsOneWidget);
        }
      },
    );
  }
}
