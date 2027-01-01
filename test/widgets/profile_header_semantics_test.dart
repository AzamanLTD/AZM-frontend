// The profile header's icon-only actions say what they are to a screen
// reader (Azaman ID, QR code) without changing the layout.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/widgets/profile/az_profile_header.dart';

void main() {
  testWidgets(
    'profile names preserve native red hearts and whole initial emoji',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AzProfileHeader(seed: 7, name: '\u{1f44b} Ama \u2764'),
              ),
            ),
          ),
        ),
      );
      final label = tester.widget<Text>(
        find.byKey(const ValueKey('profile-name')),
      );
      expect(label.textSpan!.toPlainText(), '\u{1f44b} Ama \u2764\ufe0f');
      expect(label.semanticsLabel, '\u{1f44b} Ama \u2764');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('icon-only actions carry a semantic label', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AzProfileHeader(
                seed: 7,
                name: 'Kofi Boateng',
                handle: '@kofi',
                actions: [
                  AzProfileAction(
                    label: 'Edit profile',
                    icon: Icons.edit_outlined,
                    primary: true,
                    onTap: () {},
                  ),
                  AzProfileAction(
                    key: const ValueKey('profile-azaman-id'),
                    label: '',
                    semanticLabel: 'Azaman ID',
                    icon: Icons.badge_outlined,
                    onTap: () {},
                  ),
                  AzProfileAction(
                    key: const ValueKey('profile-qr'),
                    label: '',
                    semanticLabel: 'My QR code',
                    icon: Icons.qr_code_2_rounded,
                    onTap: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Azaman ID'), findsOneWidget);
    expect(find.bySemanticsLabel('My QR code'), findsOneWidget);
    handle.dispose();
  });
}
