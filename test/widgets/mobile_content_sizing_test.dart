import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/story_analytics_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/widgets/send/send_party.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class _Analytics extends ApiClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    return http.Response(
      jsonEncode({
        'data': {
          'totals': {'totalViews': 123456789, 'totalReplies': 0},
          'stories': [
            {
              'story': {'caption': 'Evening in town'},
              'viewCount': 123456,
              'uniqueViewerCount': 7777,
              'reactionCount': 5555,
              'replyCount': 2222,
            },
          ],
        },
      }),
      200,
    );
  }
}

Future<void> _show(WidgetTester tester, Widget child, double scale) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 1800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(_Analytics())],
      child: MaterialApp(
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: page!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'a narrow activity day retains the full amount and opens the row',
    (tester) async {
      final date = DateTime(2026, 12, 15);
      final entry = ActivityEntry(
        TransactionRecord(
          id: 'test-transfer',
          rawType: 'INTERNAL_TRANSFER',
          status: 'COMPLETED',
          amountUsdc: 0,
          createdAt: date,
          metadata: {'direction': 'in', 'amountGhs': 123456789.50},
        ),
      );
      ActivityEntry? opened;
      await _show(
        tester,
        Scaffold(
          body: ActivityDayCard(
            day: ActivityDay(date, [entry]),
            tone: AzTwoTone.of(ThemeProvider()),
            cediFirst: true,
            onOpen: (value) => opened = value,
          ),
        ),
        2,
      );
      final amount = find.descendant(
        of: find.byType(ActivityRow),
        matching: find.text(entry.amountText(cediFirst: true)),
      );
      expect(amount, findsOneWidget);
      expect(
        tester.getTopLeft(amount).dy,
        greaterThan(tester.getBottomLeft(find.byType(ActivityAvatar)).dy),
      );
      await tester.tap(amount);
      expect(opened, same(entry));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a large recipient label stays inside the rail and remains tappable',
    (tester) async {
      final person = SendRecipient(
        username: 'ama',
        source: SendRecipientSource.friend,
      );
      SendRecipient? picked;
      await _show(
        tester,
        Scaffold(
          body: RecentPeopleRail(
            people: [person],
            onPick: (p) => picked = p,
            onSearch: () {},
          ),
        ),
        2.5,
      );
      final label = find.text('Search');
      final rail = find.byKey(const ValueKey('send-recent-rail'));
      expect(
        tester.getBottomLeft(label).dy,
        lessThanOrEqualTo(tester.getBottomLeft(rail).dy),
      );
      await tester.tap(find.byKey(const ValueKey('send-recent-ama')));
      expect(picked, same(person));
      expect(tester.takeException(), isNull);
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'analytics cards wrap in 320 logical pixels with text scale $scale',
      (tester) async {
        await _show(
          tester,
          const StoryAnalyticsScreen(businessId: 'shop', businessName: 'Accra'),
          scale,
        );
        expect(find.text('Unique Viewers'), findsOneWidget);
        expect(find.text('Profile Clicks'), findsOneWidget);
        expect(find.text('123456789'), findsOneWidget);
        expect(find.text('0'), findsOneWidget);
        expect(find.text('\u2014'), findsNWidgets(4));
        expect(find.text('Evening in town'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
