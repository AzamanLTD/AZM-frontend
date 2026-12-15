// Chat money defaults to GHS when a message omits currency, while preserving
// explicit USDC when intentionally sent in USDC.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider;
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:azaman/widgets/peer_transfer_card.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

import '../support/money_access_test_support.dart';

ChatMessage _transfer({String? currency}) => ChatMessage(
  id: 'm1',
  localId: 'm1',
  senderId: '2',
  senderUsername: 'Ama',
  isMe: false,
  text: '',
  kind: MessageKind.peerTransfer,
  timestamp: DateTime(2026, 10, 20),
  amount: 50,
  currency: currency,
  metadata: const {'status': 'COMPLETED', 'reference': '#TXN-100'},
);

void main() {
  testWidgets('PremiumMessageBubble defaults transfer currency to GHS', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          unlockedMoneyAccess(),
          launchEditionServerProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(
          theme: ThemeProvider.getThemeData(AzamanTheme.light),
          home: Scaffold(
            body: PremiumMessageBubble(message: _transfer(), myUserId: 1),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    // The document card writes cedis with the cedi sign.
    expect(find.textContaining('GH₵'), findsOneWidget);
    expect(find.textContaining('USDC'), findsNothing);
  });

  testWidgets('PremiumMessageBubble preserves explicit USDC currency', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          unlockedMoneyAccess(),
          launchEditionServerProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(
          theme: ThemeProvider.getThemeData(AzamanTheme.light),
          home: Scaffold(
            body: PremiumMessageBubble(
              message: _transfer(currency: 'USDC'),
              myUserId: 1,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.textContaining('USDC'), findsOneWidget);
    expect(find.textContaining('GH₵'), findsNothing);
  });

  testWidgets('PeerTransferCard defaults currency to GHS', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PeerTransferCard(message: _transfer(), isMe: false),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('GHS'), findsOneWidget);
    expect(find.text('USDC'), findsNothing);
  });

  test('ReceiptItem.fromJson defaults missing currency to GHS', () {
    final item = ReceiptItem.fromJson({
      'id': 'r1',
      'friendshipId': 'f1',
      'amount': 25,
      'createdAt': '2026-12-09T10:00:00Z',
      'updatedAt': '2026-12-09T10:00:00Z',
    });
    expect(item.currency, 'GHS');
  });
}
