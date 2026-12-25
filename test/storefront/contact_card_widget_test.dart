import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/storefront/widgets/contact_card_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _show(WidgetTester tester, {String? phone}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: ContactCardWidget(
        props: const {'showEmail': true, 'showWebsite': true},
        business: StorefrontBusinessInfo(name: 'Makola', phoneNumber: phone),
      ),
    ),
  ),
);

void main() {
  testWidgets('offers only what the store really has', (tester) async {
    await _show(tester, phone: '+233 20 000 0000');
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('Email'), findsNothing);
    expect(find.text('Website'), findsNothing);
  });

  testWidgets('a store without a number shows no empty card', (tester) async {
    await _show(tester);
    expect(find.byType(ActionChip), findsNothing);
    expect(tester.getSize(find.byType(ContactCardWidget)), Size.zero);
  });
}
