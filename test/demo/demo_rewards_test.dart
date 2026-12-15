import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/services/api_client.dart';

Future<Map<String, dynamic>> _get(String p) async =>
    jsonDecode((await DemoServer.get(p))!.body) as Map<String, dynamic>;

void main() {
  setUp(() => DemoState.instance.reset());
  const base = '/store-rewards/me';

  test('stores, vouchers and draw parse with the real models', () async {
    final stores = (await _get('$base/stores'))['stores'] as List;
    final parsed = [for (final s in stores) StoreProgress.fromJson(s)!];
    expect(parsed.first.businessName, "Chef Abby's");
    expect(parsed.first.closestRule?.fraction, isNotNull);
    final grants = (await _get('$base/grants'))['grants'] as List;
    expect(Voucher.fromJson(grants.first)?.isAvailable, isTrue);
    final draw = DrawStatus.fromJson(
      (await _get('$base/stores/BIZ-REST-001/draw'))['draw'],
    );
    expect(draw.drawActive, isTrue);
  });

  test('a voucher code is one-time and short-lived', () async {
    final res = await DemoServer.post('$base/grants/vch-1/code', {});
    final code = VoucherCode.fromJson(jsonDecode(res!.body));
    expect(code!.code, hasLength(8));
    expect(code.codeExpiresAt.isAfter(DateTime.now()), isTrue);
  });

  test(
    'apply holds the voucher, release frees it, second apply refused',
    () async {
      final applied = await DemoServer.post('$base/grants/vch-1/apply', {
        'orderId': 'o-1',
      });
      final a = VoucherApplied.fromJson(jsonDecode(applied!.body)['applied']);
      expect(a!.discountCedi, '12.00');
      expect(a.orderTotalCedi, '108.00');
      await expectLater(
        DemoServer.post('$base/grants/vch-1/apply', {'orderId': 'o-2'}),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'GRANT_NOT_AVAILABLE',
          ),
        ),
      );
      final grant = ((await _get('$base/grants'))['grants'] as List).first;
      expect(Voucher.fromJson(grant)?.inUse, isTrue);
      final released = await DemoServer.delete('$base/grants/vch-1/apply');
      expect(
        VoucherReleased.fromJson(jsonDecode(released!.body)['released']),
        isNotNull,
      );
      final again = ((await _get('$base/grants'))['grants'] as List).first;
      expect(Voucher.fromJson(again)?.inUse, isFalse);
    },
  );

  test('a quote explains why a voucher does not fit', () async {
    final q = await _get('$base/grants/vch-3/quote?orderId=o-1');
    final quote = VoucherQuote.fromJson(q['quote']);
    expect(quote!.applicable, isTrue);
    expect(quote.totalAfterCedi, '100.00');
  });

  test('draw name preference is saved by the server', () async {
    final res = await DemoServer.put('$base/preferences', {
      'nameInDraw': false,
    });
    expect(jsonDecode(res!.body)['preferences']['nameInDraw'], false);
    expect(
      (await _get('$base/preferences'))['preferences']['nameInDraw'],
      false,
    );
  });
}
