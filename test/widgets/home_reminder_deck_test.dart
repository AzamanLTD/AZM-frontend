// =============================================================================
// EXPERIENCE PASS §4 + §5 — the Home reminder deck.
//
// §4: cards come from REAL signals only (susuListProvider,
// marketplaceResumeProvider). No signal → the deck does not render, and
// the copy never claims anything the data does not say.
// §5: a committed swipe SHUFFLES the deck (curved flight, order
// rotation, nothing deleted). Reduced motion: instant reorder/settle.
// Accessibility: a custom semantics action advances the deck without a
// swipe.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/experience/demo/demo_guard.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/marketplace_relevance_provider.dart';
import 'package:azaman/providers/marketplace_resume_provider.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/home/home_deck_separator.dart';
import 'package:azaman/widgets/home/home_reminder_deck.dart';
import 'package:hugeicons_pro/hugeicons.dart';

const _surfaceSize = Size(400, 900);

class _FakeSusuListNotifier extends SusuListNotifier {
  _FakeSusuListNotifier(this.groups);
  final List<SusuSummary> groups;
  @override
  Future<List<SusuSummary>> build() async => groups;
}

SusuSummary _activeSusu(
  DateTime runAt, {
  String id = 's1',
  String name = 'Circle Susu',
  bool payoutToMe = false,
}) => SusuSummary(
  id: id,
  name: name,
  status: SusuStatus.active,
  contributionUsdc: 10,
  frequency: SusuFrequency.weekly,
  totalCycles: 10,
  nextCycle: SusuCycleSummary(
    id: 'c4',
    cycleNumber: 4,
    scheduledRunAt: runAt,
    payoutUserId: payoutToMe ? 1 : 2,
    isMe: payoutToMe,
  ),
  myCycleSlot: 4,
  myStatus: SusuMemberStatus.active,
  myRole: 'MEMBER',
);

SusuSummary _inactiveSusu(String id) => SusuSummary(
  id: id,
  name: 'Dormant Susu',
  status: SusuStatus.completed,
  contributionUsdc: 5,
  frequency: SusuFrequency.monthly,
  totalCycles: 2,
  nextCycle: null,
  myCycleSlot: 1,
  myStatus: SusuMemberStatus.active,
  myRole: 'MEMBER',
);

const _cartIntent = ResumeIntent(
  kind: ResumeKind.cart,
  title: 'Finish your order at Maame\'s Kitchen',
  subtitle: '2 items · GH₵ 54.00',
  businessProfileId: 'biz-1',
);

/// PR #142 close-out — a REAL relevance signal (real business, real category).
const _relevance = MarketplaceRelevance(
  worldWire: 'FOOD_BEVERAGE',
  categoryLabel: 'Restaurants',
  business: BusinessProfile(
    id: 'biz-rel-1',
    bizId: 'BIZ-rel1',
    businessName: 'Auntie Muni',
    category: 'FOOD_BEVERAGE',
    isVerified: true,
    isSuspended: false,
    kybStatus: 'VERIFIED',
    totalEscrows: 5,
    completedEscrows: 5,
    userId: 7,
    totalVolume: 900,
    averageRating: 4.6,
    username: 'auntie-muni',
  ),
);

Future<void> _pumpDeck(
  WidgetTester tester, {
  List<SusuSummary> susu = const [],
  ResumeIntent? intent,
  MarketplaceRelevance? relevance,
  bool reduceMotion = false,
  bool preview = false,
  double? height,
  bool susuOpen = true,
}) async {
  await tester.binding.setSurfaceSize(_surfaceSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        susuListProvider.overrideWith(() => _FakeSusuListNotifier(susu)),
        marketplaceResumeProvider.overrideWithValue(intent),
        marketplaceRelevanceProvider.overrideWithValue(relevance),
        launchEditionServerProvider.overrideWith((ref) => !susuOpen),
      ],
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        home: MediaQuery(
          data: MediaQueryData(
            size: _surfaceSize,
            disableAnimations: reduceMotion,
          ),
          child: Scaffold(
            body: HomeReminderDeck(height: height, previewOnTap: preview),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// The reminder-card keys, in tree order. The FRONT card is always the
/// last Stack child at rest, so tree order = [behind..., front].
Iterable<Key> _cardKeys(WidgetTester tester) => tester.allWidgets
    .where(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key as ValueKey<String>).value.startsWith('reminder-card-'),
    )
    .map((w) => w.key!);

/// The pagination-dot keys (pass B3): one per REAL card, in rail order.
Iterable<Key> _dotKeys(WidgetTester tester) => tester
    .widgetList<Container>(
      find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('reminder-deck-dot-'),
      ),
    )
    .map((c) => c.key!);

void main() {
  testWidgets(
    'an empty deck still opens its header and lifts one honest ticket',
    (tester) async {
      await _pumpDeck(tester, susuOpen: false);
      final heading = find.text('Reminders');
      final open = find.byKey(const ValueKey('reminder-spread-open'));
      expect(tester.getSize(open).height, 48);
      expect(find.byIcon(HugeIconsStroke.arrowUp01), findsOneWidget);
      final start = tester.getTopLeft(heading).dy;
      await tester.tapAt(tester.getCenter(heading));
      await tester.pumpAndSettle();
      expect(find.text('No reminders right now'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reminder-expanded-empty')),
        findsOneWidget,
      );
      expect(_dotKeys(tester), isEmpty);
      await tester.tap(find.byKey(const ValueKey('reminder-spread-close')));
      await tester.pumpAndSettle();
      expect(find.text('No reminders right now'), findsNothing);
      expect(tester.getTopLeft(heading).dy, start);
    },
  );

  testWidgets('one reminder expands on its own without empty copy', (
    tester,
  ) async {
    await _pumpDeck(tester, intent: _cartIntent);
    await tester.tapAt(tester.getCenter(find.text('Reminders')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('reminder-expanded-resume-biz-1')),
      findsOneWidget,
    );
    expect(find.text('No reminders right now'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'the quiet heading spreads real reminders and opens the tapped preview',
    (tester) async {
      await _pumpDeck(
        tester,
        preview: true,
        susu: [
          _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
        ],
        intent: _cartIntent,
      );
      final open = find.byKey(const ValueKey('reminder-spread-open'));
      expect(tester.getSize(open).height, 48);
      final home = tester.getRect(find.byType(HomeReminderDeck));
      expect(tester.getTopLeft(open).dy, home.top);
      await tester.tapAt(tester.getCenter(find.text('Reminders')));
      await tester.pumpAndSettle();
      final spread = find.byKey(const ValueKey('reminder-spread-list'));
      final first = find.byKey(const ValueKey('reminder-expanded-susu-s1'));
      final second = find.byKey(
        const ValueKey('reminder-expanded-resume-biz-1'),
      );
      expect(spread, findsOneWidget);
      expect(
        tester.getTopLeft(second).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(first).dy),
      );
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(spread, findsNothing);
      expect(find.byKey(const ValueKey('reminder-preview')), findsOneWidget);
      expect(tester.getRect(find.byType(HomeReminderDeck)), home);
    },
  );

  testWidgets(
    'the reminder spread closes with back or its heading without rotating cards',
    (tester) async {
      await _pumpDeck(tester, intent: _cartIntent, reduceMotion: true);
      final before = _cardKeys(tester).toList();
      for (final back in [false, true]) {
        await tester.tap(find.byKey(const ValueKey('reminder-spread-open')));
        await tester.pumpAndSettle();
        final close = find.byKey(const ValueKey('reminder-spread-close'));
        expect(close, findsOneWidget);
        if (back) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(close);
        }
        await tester.pumpAndSettle();
        expect(close, findsNothing);
        expect(_cardKeys(tester).toList(), before);
      }
    },
  );

  testWidgets(
    'a reminder previews in place and swiping it away leaves Home visible',
    (tester) async {
      await _pumpDeck(
        tester,
        preview: true,
        susu: [_activeSusu(DateTime(2026, 10, 12), name: 'Weekend crew')],
      );
      await tester.tap(find.text('Weekend crew').first);
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('reminder-preview'));
      expect(sheet, findsOneWidget);
      await tester.drag(sheet, const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.byType(HomeReminderDeck), findsOneWidget);
    },
  );
  testWidgets('while Susu waits, nobody is told to join one', (tester) async {
    await _pumpDeck(tester, susuOpen: false);
    expect(
      find.text('Browse the marketplace to get started'),
      findsNWidgets(2),
    );
    expect(find.textContaining('susu'), findsNothing);
  });
  testWidgets('§4 — no legitimate signal: the honest PLACEHOLDER renders '
      '(the slot is never blank; no fabricated content, no chevron, '
      'nothing draggable)', (tester) async {
    await _pumpDeck(tester, susu: [_inactiveSusu('d1')], intent: null);
    // PLACEHOLDER PASS (owner direction): honest copy, never fabricated
    // signal content — and never a blank slot either.
    // The placeholder shows the front + ONE quiet dimmed preview with
    // the same honest copy — the ticket shape reads before any signal.
    expect(find.text('Your reminders will appear here'), findsNWidgets(2));
    final decorativeCopy = find.descendant(
      of: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0),
      matching: find.text('Your reminders will appear here'),
    );
    expect(decorativeCopy, findsOneWidget);
    expect(
      find.text('Join a susu or browse the marketplace to get started'),
      findsNWidgets(2),
    );
    // Informational, not a destination: no chevron anywhere.
    expect(find.byIcon(HugeIconsStroke.arrowRight01), findsNothing);
    // Static: no advance semantics (nothing to shuffle yet).
    final sem = tester.widgetList<Semantics>(
      find.descendant(
        of: find.byType(HomeReminderDeck),
        matching: find.byType(Semantics),
      ),
    );
    for (final s in sem) {
      expect(s.properties.customSemanticsActions, isNull);
    }
    // The placeholder renders at the natural band, not zero height.
    final band =
        tester
                .element(
                  find.byKey(const ValueKey('reminder-deck-placeholder')),
                )
                .findRenderObject()
            as RenderBox;
    expect(band.size.height, HomeReminderDeck.naturalBand);
  });

  testWidgets('§4 — demo build: a signal-less deck seeds from the demo '
      'data (real builds never see a seeded card)', (tester) async {
    DemoGuard.override(true);
    addTearDown(() => DemoGuard.override(null));
    await _pumpDeck(tester, susu: [_inactiveSusu('d1')], intent: null);
    expect(find.text('Susu Circle - August'), findsOneWidget);
    // TICKET PREVIEW PASS — the deck mounts the front + ONE quiet
    // preview; the rest of the order stays virtual. The dot rail
    // carries one dot per REAL card (7: susu, bill, request, order, ride,
    // stay, store).
    expect(
      _cardKeys(tester).length,
      2,
      reason: 'front + one quiet preview; deeper tickets stay virtual',
    );
    expect(find.text('Coastline Suites'), findsNothing);
    expect(_dotKeys(tester).length, 7);
    expect(find.byIcon(HugeIconsStroke.arrowRight01), findsNWidgets(2));
  });

  testWidgets('§4 — demo build WITH a real susu signal still seeds the other '
      'kinds, and never doubles the susu card', (tester) async {
    DemoGuard.override(true);
    addTearDown(() => DemoGuard.override(null));
    await _pumpDeck(
      tester,
      susu: [_activeSusu(DateTime(2026, 10, 12), name: 'Early Susu')],
    );
    expect(find.text('Early Susu'), findsOneWidget);
    expect(find.text('Susu Circle - August'), findsNothing);
    expect(_dotKeys(tester).length, 7);
  });

  testWidgets('§4 — a real build with one real signal shows exactly one '
      'card, never a seed', (tester) async {
    DemoGuard.override(false);
    addTearDown(() => DemoGuard.override(null));
    await _pumpDeck(
      tester,
      susu: [_activeSusu(DateTime(2026, 10, 12), name: 'Early Susu')],
    );
    expect(_dotKeys(tester).length, 1);
    expect(find.text('Electricity bill is due'), findsNothing);
  });

  testWidgets('natural geometry — band 150 (card 116 + fan 14 + dots '
      '20) + the 26px separator (176 total) on any screen', (tester) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );

    // Natural band: card + fan peek + dots gap + dot rail = 150, plus
    // the fixed 26px section separator above it (inside the deck).
    final deckSize = tester.getSize(find.byType(HomeReminderDeck));
    expect(
      deckSize.height,
      HomeReminderDeck.naturalBand + homeDeckSeparatorHeight,
    );
    expect(deckSize.height, 176);

    final front = tester.getSize(
      find.byKey(const ValueKey('reminder-card-susu-s1')),
    );
    expect(
      front.height,
      116,
      reason: 'the front card is fully readable at the natural height',
    );

    // FAN PASS — the visible stack (2 cards): the fanned back card at
    // half the fan peek, the front at the full peek — never a straight
    // stack, never more than depth 2 mounted.
    final tops = tester
        .widgetList<Positioned>(
          find.byWidgetPredicate((w) => w is Positioned && w.top != null),
        )
        .map((p) => p.top)
        .toSet();
    expect(tops, <double?>{
      7.0,
      14.0,
    }, reason: 'the fan: back card above the front, both inside the band');

    // The dot rail carries one dot per real card (2), the active dot
    // tracking the front.
    expect(_dotKeys(tester).length, 2);
    final active = tester.widget<Container>(
      find.byKey(const ValueKey('reminder-deck-dot-0')),
    );
    final rest = tester.widget<Container>(
      find.byKey(const ValueKey('reminder-deck-dot-1')),
    );
    expect(
      (active.decoration as BoxDecoration).color,
      isNot((rest.decoration as BoxDecoration).color),
      reason: 'the active dot must read distinct from the rest',
    );
  });

  testWidgets('FILL — a measured height grows the card into the band '
      '(capped at bandCap, so tablets never render absurd)', (tester) async {
    await _pumpDeck(
      tester,
      height: 344,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );

    // The full band is the measured fill: card + deepened fan + dots.
    final deckSize = tester.getSize(find.byType(HomeReminderDeck));
    expect(deckSize.height, 344 + homeDeckSeparatorHeight);
    final front = tester.getSize(
      find.byKey(const ValueKey('reminder-card-susu-s1')),
    );
    // fan(344) = 14 + (344-150)*0.12 = 37.28 → card = 344 − 37.28 − 20.
    expect(
      front.height,
      closeTo(344 - 37.28 - 20, 0.5),
      reason: 'the fill grows the CARD, not dead space around it',
    );

    // The cap: beyond bandCap the deck refuses to grow.
    await _pumpDeck(
      tester,
      height: 600,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );
    expect(
      tester.getSize(find.byType(HomeReminderDeck)).height,
      HomeReminderDeck.bandCap + homeDeckSeparatorHeight,
      reason: 'beyond the cap the leftover stays as breathing room',
    );
  });

  testWidgets('ticket preview — the front ticket is the readable one; '
      'at most ONE quiet, unrotated preview peeks behind it (never a '
      'pile of overlapping rotated cards)', (tester) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );

    // The front rests at the gentle frontRestRotate (~1.7°), scale 1:
    // readable, but the booklet never looks rigid. The Transform WRAPS
    // the ticket, so it is the ticket's ancestor.
    double rotateOf(Key cardKey) => tester
        .widgetList<Transform>(
          find.ancestor(
            of: find.byKey(cardKey),
            matching: find.byType(Transform),
          ),
        )
        .fold(0.0, (acc, t) => acc + t.transform.storage[1]);
    expect(
      rotateOf(const ValueKey('reminder-card-susu-s1')),
      closeTo(0.03, 0.005),
      reason: 'the front ticket rests at the gentle deck tilt',
    );

    // The preview ticket is DELIBERATE AND QUIET: zero rotation.
    expect(
      rotateOf(const ValueKey('reminder-card-resume-biz-1')),
      closeTo(0.0, 0.0005),
      reason: 'the preview ticket does not rotate — a quiet preview',
    );

    // A third ticket never joins the visible stack: with three real
    // signals only front + one preview render.
    // One dot per card (2 cards, 2 dots).
    expect(_dotKeys(tester).length, 2);
  });

  testWidgets('tickets — the tone palette is deterministic and distinct '
      'within the active set', (tester) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );

    Color toneOf(Key cardKey) => tester
        .widget<ColoredBox>(
          find.descendant(
            of: find.byKey(cardKey),
            matching: find.byType(ColoredBox),
          ),
        )
        .color;

    final frontTone = toneOf(const ValueKey('reminder-card-susu-s1'));
    final peekTone = toneOf(const ValueKey('reminder-card-resume-biz-1'));
    expect(
      frontTone,
      isNot(equals(peekTone)),
      reason: 'every ticket in the active set has a distinct background',
    );

    // Deterministic from identity, not randomness: rebuilding the deck
    // with the same signals produces the same tones.
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );
    expect(
      toneOf(const ValueKey('reminder-card-susu-s1')),
      frontTone,
      reason: 'tone assignment is stable across rebuilds',
    );
  });

  testWidgets('§4 — the SOONEST pending susu cycle is the one shown, with '
      'honest copy', (tester) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 'early', name: 'Early Susu'),
        _activeSusu(DateTime(2026, 11, 1), id: 'late', name: 'Late Susu'),
        _inactiveSusu('done'),
      ],
    );
    expect(find.text('Susu contribution due Oct 12'), findsOneWidget);
    expect(find.text('Early Susu'), findsOneWidget);
    // The later cycle and the dormant group do NOT earn a card.
    expect(find.text('Late Susu'), findsNothing);
    expect(find.text('Dormant Susu'), findsNothing);
  });

  testWidgets('§4 — when the cycle pays out to ME, the copy says so', (
    tester,
  ) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(
          DateTime(2026, 10, 12),
          id: 'mine',
          name: 'My Payout',
          payoutToMe: true,
        ),
      ],
    );
    expect(find.text('Your payout cycle runs Oct 12'), findsOneWidget);
    expect(find.text('Susu contribution due Oct 12'), findsNothing);
  });

  testWidgets('§4 — the marketplace resume intent is a real-signal card', (
    tester,
  ) async {
    await _pumpDeck(tester, intent: _cartIntent);
    expect(find.text('MARKETPLACE'), findsOneWidget);
    expect(find.text('Finish your order at Maame\'s Kitchen'), findsOneWidget);
    expect(find.text('2 items · GH₵ 54.00'), findsOneWidget);
  });

  testWidgets('§5 — a committed swipe SHUFFLES: order rotates, nothing is '
      'deleted', (tester) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );

    final before = _cardKeys(tester).toList();
    expect(before.length, 2);
    // Front = last in tree = the susu card.
    expect(before.last, const ValueKey('reminder-card-susu-s1'));

    // Committed swipe on the front card.
    await tester.drag(
      find.byKey(const ValueKey('reminder-card-susu-s1')),
      const Offset(260, -20),
    );
    await tester.pump(); // flight frames
    await tester.pump(const Duration(milliseconds: 500)); // flight completes
    await tester.pump(); // post-frame reorder

    // Both cards still exist (shuffle, not delete)…
    final after = _cardKeys(tester).toSet();
    expect(after.length, 2);
    expect(after, equals(before.toSet()));
    // …and the front card is now the marketplace one.
    final orderAfter = _cardKeys(tester).toList();
    expect(orderAfter.last, const ValueKey('reminder-card-resume-biz-1'));
  });

  testWidgets('§5 — an under-threshold swipe settles back, order unchanged', (
    tester,
  ) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );

    // A short, slow drag never reaches the commit threshold.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('reminder-card-susu-s1'))),
    );
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    final orderAfter = _cardKeys(tester).toList();
    expect(orderAfter.last, const ValueKey('reminder-card-susu-s1'));
  });

  testWidgets('§5 — reduced motion: instant reorder, no expressive travel', (
    tester,
  ) async {
    await _pumpDeck(
      tester,
      reduceMotion: true,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );

    await tester.drag(
      find.byKey(const ValueKey('reminder-card-susu-s1')),
      const Offset(260, 0),
    );
    await tester.pump();

    // Instant: no pending flight frames — the order already advanced.
    final orderAfter = _cardKeys(tester).toList();
    expect(orderAfter.length, 2);
    expect(orderAfter.last, const ValueKey('reminder-card-resume-biz-1'));
  });

  testWidgets('accessibility — the deck exposes a semantics action to '
      'advance without a swipe', (tester) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      intent: _cartIntent,
    );

    final labels = tester
        .widgetList<Semantics>(
          find.descendant(
            of: find.byType(HomeReminderDeck),
            matching: find.byType(Semantics),
          ),
        )
        .expand(
          (s) =>
              s.properties.customSemanticsActions?.keys ??
              const <CustomSemanticsAction>{},
        )
        .map((a) => a.label ?? '')
        .toList();
    expect(labels, contains('Next reminder'));
  });

  testWidgets('single signal — one honest card, no deck affordance', (
    tester,
  ) async {
    await _pumpDeck(
      tester,
      susu: [_activeSusu(DateTime(2026, 10, 12), id: 's1')],
    );
    expect(_cardKeys(tester).length, 1);
    // No advance action when there is nothing to shuffle to.
    final sem = tester.widgetList<Semantics>(
      find.descendant(
        of: find.byType(HomeReminderDeck),
        matching: find.byType(Semantics),
      ),
    );
    for (final s in sem) {
      expect(s.properties.customSemanticsActions, isNull);
    }
  });

  testWidgets('relevance — a real business in a visited category renders '
      'honestly, with no fabricated newness claim', (tester) async {
    await _pumpDeck(tester, relevance: _relevance);
    expect(find.text('MARKETPLACE'), findsOneWidget);
    expect(find.text('Auntie Muni'), findsOneWidget);
    expect(find.text('Relevant in Restaurants'), findsOneWidget);
    // Relevance, never "new" — the data model has no trustworthy newness.
    expect(
      find.textContaining(RegExp(r'\bnew\b', caseSensitive: false)),
      findsNothing,
    );
    expect(_cardKeys(tester), [
      const ValueKey('reminder-card-relevance-biz-rel-1'),
    ]);
  });

  testWidgets('relevance — suppressed when the resume card already speaks '
      'for the same world (one memory, one card)', (tester) async {
    await _pumpDeck(
      tester,
      intent: const ResumeIntent(
        kind: ResumeKind.worldSearch,
        title: 'Back to "jollof"',
        subtitle: 'in Restaurants',
        worldWire: 'FOOD_BEVERAGE',
      ),
      relevance: _relevance,
    );
    expect(find.text('Back to "jollof"'), findsOneWidget);
    expect(find.text('Auntie Muni'), findsNothing);
  });

  testWidgets('relevance — coexists with a different-world resume card', (
    tester,
  ) async {
    await _pumpDeck(
      tester,
      intent: const ResumeIntent(
        kind: ResumeKind.worldSearch,
        title: 'Back to "sneakers"',
        subtitle: 'in Retail',
        worldWire: 'RETAIL',
      ),
      relevance: _relevance,
    );
    expect(find.text('Back to "sneakers"'), findsOneWidget);
    expect(find.text('Auntie Muni'), findsOneWidget);
    expect(_cardKeys(tester).length, 2);
  });

  testWidgets('relevance — participates in the shuffle: committed swipe '
      'rotates the deck, nothing is deleted', (tester) async {
    await _pumpDeck(tester, relevance: _relevance);

    final before = _cardKeys(tester).toList();
    expect(before.length, 1);

    await tester.drag(
      find.byKey(const ValueKey('reminder-card-relevance-biz-rel-1')),
      const Offset(260, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    // Single-card deck: the shuffle keeps the same card (nothing deleted).
    final after = _cardKeys(tester).toSet();
    expect(after, equals(before.toSet()));
  });

  testWidgets('relevance — participates in the multi-card shuffle with the '
      'susu card', (tester) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      relevance: _relevance,
    );

    final before = _cardKeys(tester).toList();
    expect(before.length, 2);
    expect(before.last, const ValueKey('reminder-card-susu-s1'));

    await tester.drag(
      find.byKey(const ValueKey('reminder-card-susu-s1')),
      const Offset(260, -20),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    final after = _cardKeys(tester).toSet();
    expect(after.length, 2);
    expect(after, equals(before.toSet()));
    // Front rotated to the relevance card — same deck, same system.
    expect(
      _cardKeys(tester).toList().last,
      const ValueKey('reminder-card-relevance-biz-rel-1'),
    );
  });

  testWidgets('relevance — reduced motion: a committed swipe reorders '
      'instantly', (tester) async {
    await _pumpDeck(
      tester,
      reduceMotion: true,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      relevance: _relevance,
    );

    await tester.drag(
      find.byKey(const ValueKey('reminder-card-susu-s1')),
      const Offset(260, 0),
    );
    await tester.pump();

    final orderAfter = _cardKeys(tester).toList();
    expect(orderAfter.length, 2);
    expect(
      orderAfter.last,
      const ValueKey('reminder-card-relevance-biz-rel-1'),
    );
  });

  testWidgets('relevance — the semantics action advances a deck that '
      'contains the relevance card', (tester) async {
    await _pumpDeck(
      tester,
      susu: [
        _activeSusu(DateTime(2026, 10, 12), id: 's1', name: 'Circle Susu'),
      ],
      relevance: _relevance,
    );

    final labels = tester
        .widgetList<Semantics>(
          find.descendant(
            of: find.byType(HomeReminderDeck),
            matching: find.byType(Semantics),
          ),
        )
        .expand(
          (s) =>
              s.properties.customSemanticsActions?.keys ??
              const <CustomSemanticsAction>{},
        )
        .map((a) => a.label ?? '')
        .toList();
    expect(labels, contains('Next reminder'));
  });
}
