// The Azaman ID screen: the six states, "—" for unknown values, a QR that
// holds the Azaman number, a card with no money on it, the share link and the
// three hats. A fake repository stands in for the network.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/azaman_id/azaman_id_hat.dart';
import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/azaman_id/azaman_id_scan_result.dart';
import 'package:azaman/azaman_id/azaman_id_screen.dart';
import 'package:azaman/providers/theme_provider.dart';

class FakeIdRepo implements AzamanIdRepository {
  FakeIdRepo(this.onLoad);
  Future<AzamanIdData> Function() onLoad;
  Future<bool> Function(bool) onSet = (v) async => v;
  final saved = <bool>[];

  @override
  Future<AzamanIdData> load() => onLoad();

  @override
  Future<bool> setDiscoverable(bool enabled) {
    saved.add(enabled);
    return onSet(enabled);
  }

  @override
  Future<AzamanIdScanned> lookup(String number) async =>
      AzamanIdScanned(number: number);
}

const _number = 'AZM-123456789';

AzamanIdData card({
  AzamanIdSeal? seal = AzamanIdSeal.verified,
  String? number = _number,
  String? name = 'Kofi Mensah',
  String? username = 'kofi_mensah',
  DateTime? since,
  bool? discoverable,
}) => AzamanIdData(
  displayName: name,
  username: username,
  azamanNumber: number,
  memberSince: since ?? DateTime.utc(2025, 10, 3, 12),
  discoverable: discoverable,
  seal: seal,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<ThemeProvider> loadedTheme() async {
    final p = ThemeProvider();
    var guard = 0;
    while (!p.isLoaded && guard++ < 100) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(p.isLoaded, isTrue);
    return p;
  }

  Widget harness(
    ThemeProvider tp,
    FakeIdRepo repo, {
    AzamanIdHat hat = const AzamanIdHat.customer(),
    double textScale = 1.0,
    bool reduceMotion = false,
    List<String>? shared,
  }) => UncontrolledProviderScope(
    container: ProviderContainer(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        azamanIdRepositoryProvider.overrideWithValue(repo),
        azamanIdHatProvider.overrideWith((ref) async => hat),
        azamanIdShareProvider.overrideWithValue((text) async {
          shared?.add(text);
        }),
      ],
    ),
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
      home: const AzamanIdScreen(),
    ),
  );

  Future<void> open(
    WidgetTester tester,
    FakeIdRepo repo, {
    AzamanIdHat hat = const AzamanIdHat.customer(),
    double textScale = 1.0,
    bool reduceMotion = false,
    List<String>? shared,
  }) async {
    tester.view.physicalSize = const Size(1170, 4200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tp = (await tester.runAsync(loadedTheme))!;
    await tester.pumpWidget(
      harness(
        tp,
        repo,
        hat: hat,
        textScale: textScale,
        reduceMotion: reduceMotion,
        shared: shared,
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  String heading(WidgetTester t) => (t.widget<Text>(
    find.byKey(const ValueKey('azaman-id-seal-heading')),
  )).data!;

  group('the six states', () {
    testWidgets('loading shows a skeleton and no values', (tester) async {
      final never = Completer<AzamanIdData>();
      await open(tester, FakeIdRepo(() => never.future));
      expect(find.byKey(const ValueKey('azaman-id-skeleton')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('azaman-id-seal-heading')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('azaman-id-qr')), findsNothing);
    });

    testWidgets('unknown: the status could not be read', (tester) async {
      await open(tester, FakeIdRepo(() async => card(seal: null)));
      expect(heading(tester), "Can't check right now");
      expect(find.text('Try again'), findsOneWidget);
      expect(find.byKey(const ValueKey('az-id-seal-unknown')), findsOneWidget);
    });

    testWidgets('unknown: the whole card could not be loaded', (tester) async {
      var calls = 0;
      final repo = FakeIdRepo(() async {
        calls++;
        if (calls == 1) throw const AzamanIdLoadError();
        return card();
      });
      await open(tester, repo);
      expect(find.byKey(const ValueKey('azaman-id-failed')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('azaman-id-retry')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('azaman-id-failed')), findsNothing);
      expect(heading(tester), 'Verified');
    });

    testWidgets('unverified: outline Seal and a Verify button', (tester) async {
      await open(
        tester,
        FakeIdRepo(() async => card(seal: AzamanIdSeal.unverified)),
      );
      expect(heading(tester), 'Not verified yet');
      expect(find.text('Verify'), findsOneWidget);
      expect(find.byKey(const ValueKey('az-id-seal-outline')), findsOneWidget);
    });

    testWidgets('pending: under review, check status', (tester) async {
      await open(
        tester,
        FakeIdRepo(() async => card(seal: AzamanIdSeal.pending)),
      );
      expect(heading(tester), 'Under review');
      expect(find.text('Check status'), findsOneWidget);
    });

    testWidgets('verified: no button, the server’s word only', (tester) async {
      await open(tester, FakeIdRepo(() async => card()));
      expect(heading(tester), 'Verified');
      expect(find.byKey(const ValueKey('azaman-id-seal-action')), findsNothing);
    });

    testWidgets('rejected: not valid, verify again', (tester) async {
      await open(
        tester,
        FakeIdRepo(() async => card(seal: AzamanIdSeal.rejected)),
      );
      expect(heading(tester), 'Verification not valid');
      expect(find.text('Verify again'), findsOneWidget);
    });
  });

  group('values', () {
    testWidgets('unknown values read a dash, never 0 or a guess', (
      tester,
    ) async {
      await open(
        tester,
        FakeIdRepo(
          () async => const AzamanIdData(seal: AzamanIdSeal.unverified),
        ),
      );
      expect(find.text('—'), findsWidgets);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('azaman-id-number')))
            .data,
        '—',
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('azaman-id-since'))).data,
        '—',
      );
      expect(find.text('0'), findsNothing);
      expect(find.text('Guest'), findsNothing);
      // No number, no code to scan, no share.
      expect(find.byKey(const ValueKey('azaman-id-qr')), findsNothing);
      expect(find.byKey(const ValueKey('azaman-id-share')), findsNothing);
    });

    testWidgets('the number is grouped and the month and year are shown', (
      tester,
    ) async {
      await open(tester, FakeIdRepo(() async => card()));
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('azaman-id-number')))
            .data,
        'AZM-123-456-789',
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('azaman-id-since'))).data,
        'Oct 2025',
      );
      expect(find.text('Kofi Mensah'), findsOneWidget);
      expect(find.text('@kofi_mensah'), findsOneWidget);
    });

    testWidgets('the QR holds the Azaman number, not the handle', (
      tester,
    ) async {
      await open(tester, FakeIdRepo(() async => card()));
      final code = tester.widget<AzamanIdQr>(find.byType(AzamanIdQr));
      expect(code.payload, 'azaman://id/$_number');
      expect(code.payload!.contains('kofi_mensah'), isFalse);
      final qr = tester.widget<QrImageView>(
        find.byKey(const ValueKey('azaman-id-qr')),
      );
      expect(qr.errorCorrectionLevel, QrErrorCorrectLevel.H);
    });

    testWidgets('no money, volume or USDC appears on the card', (tester) async {
      await open(tester, FakeIdRepo(() async => card(discoverable: true)));
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
          .join(' | ');
      expect(
        RegExp(
          r'volume|usdc|balance|GH₵|GHS|\$|spent|revenue',
          caseSensitive: false,
        ).hasMatch(texts),
        isFalse,
        reason: texts,
      );
    });

    testWidgets('lays out at 2x text under reduced motion', (tester) async {
      await open(
        tester,
        FakeIdRepo(() async => card(seal: AzamanIdSeal.rejected)),
        textScale: 2.0,
        reduceMotion: true,
      );
      expect(tester.takeException(), isNull);
      expect(heading(tester), 'Verification not valid');
    });
  });

  group('narrow layout', () {
    testWidgets('the Azaman number stays on one line at 2x text', (
      tester,
    ) async {
      await open(
        tester,
        FakeIdRepo(() async => card()),
        textScale: 2.0,
        reduceMotion: true,
      );
      tester.view.physicalSize = const Size(1080, 4200);
      tester.view.devicePixelRatio = 3;
      await tester.pump();
      final box = tester.renderObject<RenderBox>(
        find.byKey(const ValueKey('azaman-id-number')),
      );
      // One line at 18pt x 2 is far shorter than two lines; a wrapped number
      // would be roughly twice this tall.
      expect(box.size.height, lessThan(18 * 2 * 1.6));
      expect(tester.takeException(), isNull);
    });
  });

  group('sharing', () {
    testWidgets('the share sheet offers the azaman.tech link and shares it', (
      tester,
    ) async {
      final shared = <String>[];
      await open(tester, FakeIdRepo(() async => card()), shared: shared);
      await tester.tap(find.byKey(const ValueKey('azaman-id-share')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('azaman-id-share-link')))
            .data,
        'https://azaman.tech/id/$_number',
      );
      await tester.tap(find.byKey(const ValueKey('azaman-id-sheet-share')));
      await tester.pumpAndSettle();
      expect(shared, ['https://azaman.tech/id/$_number']);
    });
  });

  group('privacy', () {
    testWidgets('the switch is shown only when the server sent the value', (
      tester,
    ) async {
      await open(tester, FakeIdRepo(() async => card(discoverable: null)));
      expect(
        find.byKey(const ValueKey('azaman-id-discoverable')),
        findsNothing,
      );
    });

    testWidgets('it reads Saving until the server answers, then flips', (
      tester,
    ) async {
      final repo = FakeIdRepo(() async => card(discoverable: true));
      final answer = Completer<bool>();
      repo.onSet = (_) => answer.future;
      await open(tester, repo);
      await tester.tap(find.byKey(const ValueKey('azaman-id-discoverable')));
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      expect(
        find.textContaining('Off.'),
        findsNothing,
        reason: 'nothing shows as changed before the server answers',
      );
      answer.complete(false);
      await tester.pump();
      await tester.pump();
      expect(repo.saved, [false]);
      expect(find.textContaining('Off.'), findsOneWidget);
    });

    testWidgets('a refused save says so and keeps the old value', (
      tester,
    ) async {
      final repo = FakeIdRepo(() async => card(discoverable: true));
      repo.onSet = (_) async => throw const AzamanIdLoadError();
      await open(tester, repo);
      await tester.tap(find.byKey(const ValueKey('azaman-id-discoverable')));
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('azaman-id-save-error')),
        findsOneWidget,
      );
      expect(find.textContaining('On.'), findsOneWidget);
    });
  });

  group('the hats', () {
    testWidgets('a customer has no tag and no business block', (tester) async {
      await open(tester, FakeIdRepo(() async => card()));
      expect(find.byKey(const ValueKey('azaman-id-hat-tag')), findsNothing);
      expect(find.byKey(const ValueKey('azaman-id-business')), findsNothing);
    });

    testWidgets('staff clocked in read On shift; the card is unchanged', (
      tester,
    ) async {
      await open(
        tester,
        FakeIdRepo(() async => card()),
        hat: const AzamanIdHat.staff(
          workplaceName: "Kofi's Kitchen",
          onShift: true,
        ),
      );
      expect(find.text("On shift · Kofi's Kitchen"), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('azaman-id-number')))
            .data,
        'AZM-123-456-789',
      );
      expect(
        tester.widget<AzamanIdQr>(find.byType(AzamanIdQr)).payload,
        'azaman://id/$_number',
      );
    });

    testWidgets('staff not clocked in never read On shift', (tester) async {
      await open(
        tester,
        FakeIdRepo(() async => card()),
        hat: const AzamanIdHat.staff(workplaceName: "Kofi's Kitchen"),
      );
      expect(find.text("Works at · Kofi's Kitchen"), findsOneWidget);
      expect(find.textContaining('On shift'), findsNothing);
    });

    testWidgets('an owner sees the business block with a yes/no Seal', (
      tester,
    ) async {
      await open(
        tester,
        FakeIdRepo(() async => card()),
        hat: const AzamanIdHat.owner(
          businessName: "Kofi's Kitchen",
          bizId: 'BIZ-123456789',
          businessVerified: true,
        ),
      );
      expect(find.text("My Business · Kofi's Kitchen"), findsOneWidget);
      expect(find.byKey(const ValueKey('azaman-id-business')), findsOneWidget);
      expect(find.textContaining('Business verified'), findsOneWidget);
    });

    test('the hat is picked from what the server confirmed', () {
      expect(resolveAzamanIdHat().kind, AzamanIdHatKind.customer);
      expect(
        resolveAzamanIdHat(staffBusinessName: 'Shop').kind,
        AzamanIdHatKind.staff,
      );
      expect(
        resolveAzamanIdHat(
          ownedBusinessName: 'Mine',
          staffBusinessName: 'Shop',
        ).kind,
        AzamanIdHatKind.owner,
      );
      expect(
        resolveAzamanIdHat(staffBusinessName: ' ').kind,
        AzamanIdHatKind.customer,
      );
    });
  });

  group('the scan result', () {
    testWidgets('shows what the lookup returns and a dash for the rest', (
      tester,
    ) async {
      final tp = (await tester.runAsync(loadedTheme))!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [themeProvider.overrideWith((ref) => tp)],
          child: const MaterialApp(
            home: Scaffold(
              body: AzamanIdScanResult(
                person: AzamanIdScanned(number: _number, name: 'Ama Boateng'),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Ama Boateng'), findsOneWidget);
      expect(find.text('AZM-123-456-789'), findsOneWidget);
      expect(find.text('Identity check: —'), findsOneWidget);
    });
  });
}
