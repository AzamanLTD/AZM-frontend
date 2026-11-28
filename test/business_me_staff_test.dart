import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';

// GET /business/me answers for staff too (their employer's business, so the
// business portal works for them). In the app, "my business" stays the one
// the user owns: staff keep the worker hub.
class _MeClient extends ApiClient {
  _MeClient(this.body);
  final Map<String, dynamic> body;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => http.Response(jsonEncode(body), 200);
}

Map<String, dynamic> _biz() => {
  'id': 'bp-1',
  'bizId': 'BIZ-1',
  'userId': 20,
  'businessName': 'Chef Abby',
  'category': 'FOOD_BEVERAGE',
};

void main() {
  test('the owner gets their business', () async {
    final svc = BusinessService(apiClient: _MeClient({'success': true, 'business': _biz(), 'access': {'isOwner': true, 'permissions': ['*']}}));
    expect((await svc.getMyBusiness())?.bizId, 'BIZ-1');
  });

  test("staff do not get their employer's business as their own", () async {
    final svc = BusinessService(apiClient: _MeClient({'success': true, 'business': _biz(), 'access': {'isOwner': false, 'permissions': ['reservations.view']}}));
    expect(await svc.getMyBusiness(), isNull);
  });

  test('an older backend without access still works', () async {
    final svc = BusinessService(apiClient: _MeClient({'success': true, 'business': _biz()}));
    expect((await svc.getMyBusiness())?.bizId, 'BIZ-1');
  });

  group('staff access', () {
    test("staff get their employer's business and their rights", () async {
      final svc = BusinessService(apiClient: _MeClient({'success': true, 'business': _biz(), 'access': {'isOwner': false, 'permissions': ['reservations.manage', 'orders.view']}}));
      final access = await svc.getStaffAccess();
      expect(access?.business.businessName, 'Chef Abby');
      expect(access?.can('orders.view'), isTrue);
      expect(access?.can('settings.manage'), isFalse);
      expect(access?.canCheckIn, isTrue);
    });

    test('front desk without a check-in right gets no scanner', () async {
      final svc = BusinessService(apiClient: _MeClient({'success': true, 'business': _biz(), 'access': {'isOwner': false, 'permissions': ['reservations.view']}}));
      expect((await svc.getStaffAccess())?.canCheckIn, isFalse);
    });

    test('an owner, or an older backend, is not staff', () async {
      final owner = BusinessService(apiClient: _MeClient({'success': true, 'business': _biz(), 'access': {'isOwner': true, 'permissions': ['*']}}));
      expect(await owner.getStaffAccess(), isNull);
      final older = BusinessService(apiClient: _MeClient({'success': true, 'business': _biz()}));
      expect(await older.getStaffAccess(), isNull);
    });

    test('a staff member holding every right (*) can check in', () {
      final access = StaffAccess(business: BusinessProfile.fromJson(_biz()), permissions: {'*'});
      expect(access.canCheckIn, isTrue);
      expect(access.can('settings.manage'), isTrue);
    });
  });
}
