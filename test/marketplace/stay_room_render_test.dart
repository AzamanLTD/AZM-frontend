import 'package:azaman/marketplace/experiences/hotel/stay_room_render.dart';
import 'package:azaman/visual/az_render_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  String? tier,
  bool reduced = false,
}) async {
  SharedPreferences.setMockInitialValues({
    if (tier != null) 'azaman_visual_tier_override': tier,
  });
  Widget app = MaterialApp(
    home: Scaffold(
      body: Center(child: SizedBox(width: 360, child: child)),
    ),
  );
  app = MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: app,
  );
  await tester.pumpWidget(tier == null ? app : ProviderScope(child: app));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
}

void main() {
  test('room type maps to a render, unknown shows the double room', () {
    expect(stayRoomKindFor('DELUXE_SUITE'), StayRoomKind.suite);
    expect(stayRoomKindFor('Family Room'), StayRoomKind.suite);
    expect(stayRoomKindFor('twin'), StayRoomKind.twin);
    expect(stayRoomKindFor('Standard'), StayRoomKind.single);
    expect(stayRoomKindFor('King'), StayRoomKind.double);
    expect(stayRoomKindFor(null), StayRoomKind.double);
    expect(stayRoomAsset(StayRoomKind.twin, 3), endsWith('room_twin_03.webp'));
    expect(stayRoomFrames(StayRoomKind.suite), hasLength(kStayRoomFrames));
  });

  testWidgets('preview without a scope is Lite: drags, says "—" for no bed', (
    tester,
  ) async {
    await _pump(tester, const StayRoomPreview(roomType: 'Double'));
    expect(find.byType(AzRenderTurntable), findsOneWidget);
    expect(find.textContaining('Drag to turn the room'), findsOneWidget);
    expect(find.textContaining('Bed: —'), findsOneWidget);
    expect(find.byKey(const ValueKey('az-turntable-prev')), findsNothing);
  });

  testWidgets('preview names the bed the server sent', (tester) async {
    await _pump(
      tester,
      const StayRoomPreview(roomType: 'Double', bed: '1 King'),
    );
    expect(find.textContaining('Bed: 1 King'), findsOneWidget);
  });

  testWidgets('Still tier (explicit): arrows, no drag, 48dp buttons', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      const StayRoomPreview(roomType: 'Suite'),
      tier: 'still',
    );
    expect(find.textContaining('Use the arrows'), findsOneWidget);
    final next = find.byKey(const ValueKey('az-turntable-next'));
    expect(next, findsOneWidget);
    expect(tester.getSize(next), const Size(48, 48));
    await tester.tap(next);
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.getSemantics(find.byType(AzRenderTurntable)).value,
      'View 8 of 12',
    );
    handle.dispose();
  });

  testWidgets('reduced motion gives Still even when Full is chosen', (
    tester,
  ) async {
    await _pump(
      tester,
      const StayRoomPreview(roomType: 'Single'),
      tier: 'full',
      reduced: true,
    );
    expect(find.byKey(const ValueKey('az-turntable-next')), findsOneWidget);
  });

  testWidgets('Lite: dragging turns the room', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      const StayRoomPreview(roomType: 'Double'),
      tier: 'lite',
    );
    final sem = tester.getSemantics(find.byType(AzRenderTurntable));
    expect(sem.value, 'View 7 of 12');
    await tester.drag(
      find.byKey(const ValueKey('az-turntable-drag')),
      const Offset(-80, 0),
    );
    await tester.pump();
    expect(
      tester.getSemantics(find.byType(AzRenderTurntable)).value,
      'View 10 of 12',
    );
    handle.dispose();
  });

  testWidgets('a render that cannot load falls back to the painted scene', (
    tester,
  ) async {
    await _pump(
      tester,
      AzRenderTurntable(
        frames: const [AssetImage('assets/render/none/missing.webp')],
        fallback: const Text('painted'),
        semanticLabel: 'x',
      ),
    );
    expect(find.text('painted'), findsOneWidget);
  });

  testWidgets('facade hero and room thumb build with the cut-out assets', (
    tester,
  ) async {
    await _pump(tester, const StayFacadeHero(height: 200));
    expect(find.byKey(const ValueKey('stay-facade')), findsOneWidget);
    await _pump(
      tester,
      const SizedBox(height: 100, child: StayRoomThumb(roomType: 'Twin')),
    );
    expect(find.byKey(const ValueKey('stay-room-thumb-twin')), findsOneWidget);
  });
}
