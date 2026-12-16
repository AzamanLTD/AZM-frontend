// Captures of the three finance moments in a thread, with the edition off, so request and split show in full, light and dark. (In
// the launch edition they are not built at all; the widget test covers that.) Rendered on Linux with the pinned Flutter; never
// regenerate these on another OS.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider;
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat/chat_finance_moment.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/visual/az_tier.dart';

import '../../support/fixed_tier_support.dart';
import '../../support/money_access_test_support.dart';
import '../golden_harness.dart';

ChatFinanceData _data(Map<String, dynamic> meta) => ChatFinanceData.fromMessage(
  ChatMessage.fromJson({
    'id': 'f',
    'senderId': 2,
    'content': '',
    'messageType': 'FINANCE_MOMENT',
    'metadata': meta,
    'createdAt': DateTime(2026, 12, 1).toIso8601String(),
  }, myUserId: '1'),
)!;

Widget _thread() => ProviderScope(
  overrides: [
    fixedTier(AzTier.still),
    launchEditionServerProvider.overrideWith((ref) => false),
    unlockedMoneyAccess(),
  ],
  child: Consumer(
    builder: (context, ref, _) {
      final tone = ChatTone.of(ref.watch(themeProvider));
      return Material(
        color: tone.groundFill,
        child: ChatToneScope(
          tone: tone,
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: ChatFinanceMomentCard(
                  isMe: false,
                  data: _data({
                    'financeMoment': 'split',
                    'title': 'Friday dinner at Republic Bar',
                    'amountGhs': '480.00',
                    'people': [
                      {'name': 'Bella', 'status': 'PAID'},
                      {'name': 'Pyrax', 'status': 'PENDING'},
                      {'name': 'Lamar', 'status': 'PAID'},
                      {'name': 'Ibrah', 'status': 'PENDING'},
                    ],
                  }),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: ChatFinanceMomentCard(
                  isMe: true,
                  data: _data({
                    'financeMoment': 'request',
                    'title': 'Your share of the speaker rental',
                    'amountGhs': '150.00',
                  }),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: ChatFinanceMomentCard(
                  isMe: false,
                  data: _data({
                    'financeMoment': 'receipt',
                    'title': 'Snacks order, Kaneshie',
                    'amountGhs': '64.50',
                    'status': 'PAID',
                  }),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: ChatFinanceMomentCard(
                  isMe: false,
                  data: _data({
                    'financeMoment': 'split',
                    'title': 'Trip fuel',
                    'people': [
                      {'name': 'Kojo'},
                      {'name': 'Esi'},
                    ],
                  }),
                ),
              ),
            ],
          ),
        ),
      );
    },
  ),
);

void main() {
  for (final dark in [false, true]) {
    testWidgets('finance moments ${dark ? 'dark' : 'light'}', (tester) async {
      SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
      await pumpGoldenSurface(
        tester,
        brightness: dark ? Brightness.dark : Brightness.light,
        surfaceSize: const Size(390, 900),
        pixelRatio: 2,
        home: goldenNoMotion(_thread()),
      );
      await expectLater(
        find.byType(ListView),
        matchesGoldenFile('finance_moments_${dark ? 'dark' : 'light'}.png'),
      );
    });
  }
}
