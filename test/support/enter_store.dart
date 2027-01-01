import 'package:azaman/storefront/widgets/business_welcome.dart';
import 'package:flutter_test/flutter_test.dart';

/// Follow the same browse path as a shopper. Shared item links and ongoing
/// visits already open the destination, without a second welcome.
Future<void> enterStoreIfOffered(WidgetTester tester) async {
  final entrance = find.byType(BusinessWelcome);
  if (entrance.evaluate().isEmpty) return;
  await tester.pump(const Duration(milliseconds: 900));
  final browse = find.text(
    tester.widget<BusinessWelcome>(entrance).browseLabel,
  );
  await tester.ensureVisible(browse);
  await tester.pump();
  await tester.tap(browse);
  await tester.pump();
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(entrance, findsNothing);
}
