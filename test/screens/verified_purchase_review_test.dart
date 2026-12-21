import 'package:azaman/models/business_models.dart';
import 'package:azaman/screens/marketplace/leave_review_sheet.dart';
import 'package:azaman/services/business_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Reviews extends BusinessService {
  final posted = <Map<String, dynamic>>[];
  bool fail = false, mismatch = false;
  @override
  Future<List<ReviewPurchase>> reviewPurchases(String businessId) async {
    expect(businessId, 'shop');
    if (fail) throw Exception('private response');
    return [
      ReviewPurchase.parse({
        'id': 'o',
        'sourceType': 'ORDER',
        'reference': 'ORD-A',
      }),
      ReviewPurchase.parse({
        'id': 'i',
        'sourceType': 'INVOICE',
        'reference': 'INV-B',
      }),
    ];
  }

  @override
  Future<BusinessReview> createReview(Map<String, dynamic> data) async {
    posted.add(data);
    return BusinessReview.fromJson({
      ...data,
      'id': 'review',
      if (mismatch) 'orderId': 'another',
    });
  }
}

Future<void> _showReview(
  WidgetTester t,
  _Reviews reviews, {
  ReviewPurchase? source,
}) async {
  SharedPreferences.setMockInitialValues({});
  await t.pumpWidget(
    ProviderScope(
      overrides: [businessServiceProvider.overrideWithValue(reviews)],
      child: MaterialApp(
        home: Scaffold(
          body: LeaveReviewSheet(
            businessId: 'shop',
            name: 'Test store',
            purchase: source,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('choose a paid invoice after a failed read and post it once', (
    t,
  ) async {
    final service = _Reviews()..fail = true;
    await _showReview(t, service);
    expect(find.text('Submit review'), findsNothing);
    service.fail = false;
    await t.tap(find.textContaining('Try again'));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButton<ReviewPurchase>));
    await t.pumpAndSettle();
    await t.tap(find.text('Invoice INV-B').last);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('4 stars'));
    await t.pumpAndSettle();
    expect(find.textContaining('also follows this business'), findsOneWidget);
    await t.tap(find.text('Submit review'));
    await t.pumpAndSettle();
    expect(service.posted.single, {
      'businessProfileId': 'shop',
      'rating': 4,
      'comment': null,
      'sourceType': 'INVOICE',
      'invoiceId': 'i',
    });
    expect(find.text('Review submitted!'), findsOneWidget);
    expect(find.text('Update review'), findsNothing);
    expect(find.text('Submit review'), findsNothing);
  });
  testWidgets('an order reply for another purchase cannot confirm a review', (
    t,
  ) async {
    final service = _Reviews()..mismatch = true;
    await _showReview(
      t,
      service,
      source: const ReviewPurchase.order('o', 'ORD-A'),
    );
    await t.tap(find.byTooltip('1 star'));
    await t.pumpAndSettle();
    await t.tap(find.text('Submit review'));
    await t.pumpAndSettle();
    expect(service.posted.single['sourceType'], 'ORDER');
    expect(service.posted.single['orderId'], 'o');
    expect(service.posted.single.containsKey('invoiceId'), isFalse);
    expect(find.text('Review submitted!'), findsNothing);
    expect(find.textContaining('could not be confirmed'), findsOneWidget);
  });
}
