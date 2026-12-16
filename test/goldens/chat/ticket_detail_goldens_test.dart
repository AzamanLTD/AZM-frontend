// Captures of the ticket detail page: a request waiting on me, a paid
// transfer and a request of mine that was declined, light and dark. Rendered on Linux with the pinned Flutter; never
// regenerate these on another OS.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider;
import 'package:azaman/models/chat_ticket_detail.dart';
import 'package:azaman/screens/chat/ticket_detail_screen.dart';
import 'package:azaman/visual/az_tier.dart';

import '../../support/fixed_tier_support.dart';
import '../../support/money_access_test_support.dart';
import '../golden_harness.dart';

const _me = TicketParty(name: 'Kofi', isYou: true);
const _bella = TicketParty(name: 'Bella');

final _cases = <String, TicketDetail>{
  'pending': TicketDetail(
    isRequest: true,
    fromMe: false,
    state: TicketState.pending,
    me: _me,
    peer: _bella,
    currency: 'GHS',
    amount: 80,
    note: 'Gym day pass',
    reference: 'AZM-REQ-005',
    method: 'Azaman transfer',
    at: DateTime(2026, 12, 14, 14, 5),
    transferId: 't1',
  ),
  'paid': TicketDetail(
    isRequest: false,
    fromMe: true,
    state: TicketState.paid,
    me: _me,
    peer: _bella,
    currency: 'GHS',
    amount: 40,
    note: 'Taxi share',
    reference: 'AZM-TXN-002',
    method: 'Azaman transfer',
    at: DateTime(2026, 12, 14, 9, 30),
  ),
  'declined': TicketDetail(
    isRequest: true,
    fromMe: true,
    state: TicketState.declined,
    me: _me,
    peer: _bella,
    currency: 'GHS',
    amount: 150,
    note: 'Concert ticket',
    reference: 'AZM-REQ-006',
    at: DateTime(2026, 12, 13, 18, 45),
  ),
};

Widget _page(TicketDetail d) => ProviderScope(
  overrides: [
    fixedTier(AzTier.still),
    launchEditionServerProvider.overrideWith((ref) => false),
    unlockedMoneyAccess(),
  ],
  child: TicketDetailScreen(detail: d),
);

void main() {
  for (final dark in [false, true]) {
    for (final entry in _cases.entries) {
      testWidgets('ticket detail ${entry.key} ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
        await pumpGoldenSurface(
          tester,
          brightness: dark ? Brightness.dark : Brightness.light,
          surfaceSize: const Size(390, 844),
          pixelRatio: 2,
          home: goldenNoMotion(_page(entry.value)),
        );
        await expectLater(
          find.byType(TicketDetailScreen),
          matchesGoldenFile(
            'ticket_detail_${entry.key}_${dark ? 'dark' : 'light'}.png',
          ),
        );
      });
    }
  }
}
