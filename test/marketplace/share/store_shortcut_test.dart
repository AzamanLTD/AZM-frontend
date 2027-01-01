import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/marketplace/share/marketplace_share_sheet.dart';
import 'package:azaman/models/business_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Chats extends Fake implements MarketplaceShareService {
  @override
  Future<ShareRecipients> recipients() async => (
    incomplete: false,
    chats: const [
      ShareRecipient(id: '1', name: 'Ama', isGroup: false),
      ShareRecipient(id: '2', name: 'Weekend', isGroup: true),
    ],
  );
}

void main() {
  testWidgets(
    'store shortcuts belong to the chosen recipient and Cancel never sends',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final share = MarketplaceShare.store(
        BusinessProfile.fromJson({
          'id': 'b1',
          'bizId': 'BIZ-SHOP01',
          'businessName': 'Kasa Audio',
          'category': 'RETAIL',
        }),
      )!;
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            marketplaceShareServiceProvider.overrideWithValue(_Chats()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showMarketplaceShareSheet(context, share),
                  child: const Text('Share'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.tap(target);
        await t.pumpAndSettle();
      }

      final preview = find.byKey(const Key('market-share-preview-actions'));
      final chat = find.descendant(of: preview, matching: find.text('Chat'));
      final store = find.descendant(
        of: preview,
        matching: find.text('Open store'),
      );
      await tap(find.text('Share'));
      await tap(find.byKey(const Key('market-share-to-friend-1')));
      expect(find.text('Share with Ama'), findsOneWidget);
      // A short store card leaves the conversation visible on a tall phone.
      expect(
        t.getTopLeft(find.byType(MarketplaceShareSheet)).dy,
        greaterThan(190),
      );
      expect(store, findsOneWidget);
      expect(chat, findsOneWidget);
      expect(find.byKey(const Key('market-share-save')), findsNothing);
      await tap(find.byKey(const Key('market-share-none')));
      expect(chat, findsNothing);
      expect(store, findsOneWidget);
      await tap(find.byKey(const Key('market-share-change')));
      await tap(find.byKey(const Key('market-share-to-group-2')));
      expect(find.text('Share with Weekend'), findsOneWidget);
      expect(chat, findsOneWidget);
      expect(store, findsOneWidget);
      await tap(find.byKey(const Key('market-share-cancel')));
      expect(find.byType(MarketplaceShareSheet), findsNothing);
      expect(find.text('Share'), findsOneWidget);
    },
  );
}
