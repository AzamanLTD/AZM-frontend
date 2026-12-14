// Identity screen against the server's real routes. A fake repository stands
// in for the network: no provider and no live endpoint is ever called.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/kyc/kyc_repository.dart';
import 'package:azaman/screens/kyc_verification_screen.dart';
import 'package:azaman/services/api_client.dart';

class FakeKyc implements KycRepository {
  FakeKyc(this.onStatus);
  Future<KycStatusInfo> Function() onStatus;
  Future<KycStart> Function() onInit = () async => const KycStart();
  int statusCalls = 0;
  final initCalls = <Map<String, String>>[];

  @override
  Future<KycStatusInfo> status() {
    statusCalls++;
    return onStatus();
  }

  @override
  Future<KycStart> initialize({
    required String firstName,
    required String lastName,
    required KycIdType idType,
    required String idNumber,
    required String dob,
  }) {
    initCalls.add({
      'firstName': firstName,
      'lastName': lastName,
      'idType': idType.wire,
      'idNumber': idNumber,
      'dob': dob,
    });
    return onInit();
  }
}

KycStatusInfo info(
  KycPhase p, {
  bool can = false,
  String? reason,
  String? name,
}) => KycStatusInfo(
  phase: p,
  canReinitialize: can,
  reason: reason,
  legalName: name,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> pump(
    WidgetTester t,
    FakeKyc repo, {
    KycUrlOpener? opener,
    double textScale = 1,
  }) async {
    t.view.physicalSize = const Size(360 * 3, 740 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          kycRepositoryProvider.overrideWithValue(repo),
          if (opener != null) kycUrlOpenerProvider.overrideWithValue(opener),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const KycVerificationScreen(),
        ),
      ),
    );
    await t.pump();
    await t.pump();
  }

  String title(WidgetTester t) =>
      (t.widget(find.byKey(const Key('kyc-title'))) as Text).data!;

  Future<void> fill(WidgetTester t) async {
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'Ama');
    await t.enterText(fields.at(1), 'Mensah');
    await t.enterText(fields.at(2), 'G0012345');
    await t.enterText(fields.at(3), '1990-04-02');
  }

  testWidgets('shows Verified only when the server says VERIFIED', (t) async {
    await pump(t, FakeKyc(() async => info(KycPhase.verified, name: 'Ama M')));
    expect(title(t), 'Verified');
    expect(find.text('Ama M'), findsOneWidget);
    // Unknown ID fields are dashes, never blanks or zeros.
    expect(find.text('—'), findsNWidgets(2));
  });

  testWidgets('pending is a pending state with a status refresh', (t) async {
    var phase = KycPhase.pending;
    final repo = FakeKyc(() async => info(phase));
    await pump(t, repo);
    expect(title(t), 'Under review');
    expect(find.text('Verified'), findsNothing);
    phase = KycPhase.verified;
    await t.tap(find.text('Check status'));
    await t.pump();
    await t.pump();
    expect(repo.statusCalls, 2);
    expect(title(t), 'Verified');
  });

  testWidgets('rejected without a reason shows a dash and offers a retry', (
    t,
  ) async {
    await pump(t, FakeKyc(() async => info(KycPhase.rejected, can: true)));
    expect(title(t), 'Not verified');
    expect(find.text('Reason from the server'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    await t.tap(find.text('Try again'));
    await t.pump();
    expect(find.text('Start verification'), findsOneWidget);
  });

  testWidgets('rejected shows the server reason when it sends one', (t) async {
    await pump(
      t,
      FakeKyc(
        () async =>
            info(KycPhase.rejected, can: true, reason: 'ID number not found'),
      ),
    );
    expect(find.text('ID number not found'), findsOneWidget);
  });

  testWidgets('rejected and not allowed to retry offers no form', (t) async {
    await pump(t, FakeKyc(() async => info(KycPhase.rejected)));
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Start verification'), findsNothing);
  });

  testWidgets('offline status is an offline state, never a verdict', (t) async {
    final repo = FakeKyc(() async => throw const KycOffline());
    await pump(t, repo);
    expect(title(t), 'You are offline');
    expect(find.text('Verified'), findsNothing);
    repo.onStatus = () async => info(KycPhase.pending);
    await t.tap(find.text('Try again'));
    await t.pump();
    await t.pump();
    expect(title(t), 'Under review');
  });

  testWidgets('a server fault shows its message and a retry', (t) async {
    await pump(t, FakeKyc(() async => throw const KycFailure('Server error.')));
    expect(title(t), 'We could not check');
    expect(find.text('Server error.'), findsOneWidget);
  });

  testWidgets('validates before sending anything', (t) async {
    final repo = FakeKyc(() async => info(KycPhase.unverified, can: true));
    await pump(t, repo);
    await t.ensureVisible(find.text('Start verification'));
    await t.tap(find.text('Start verification'));
    await t.pump();
    expect(find.byKey(const Key('kyc-error')), findsOneWidget);
    expect(repo.initCalls, isEmpty);
  });

  testWidgets('start sends the real fields then trusts only /kyc/status', (
    t,
  ) async {
    var phase = KycPhase.unverified;
    final repo = FakeKyc(() async => info(phase, can: true));
    repo.onInit = () async {
      phase = KycPhase.pending;
      return const KycStart();
    };
    await pump(t, repo);
    await fill(t);
    await t.ensureVisible(find.text('Start verification'));
    await t.tap(find.text('Start verification'));
    await t.pump();
    await t.pump();
    expect(repo.initCalls.single, {
      'firstName': 'Ama',
      'lastName': 'Mensah',
      'idType': 'passport',
      'idNumber': 'G0012345',
      'dob': '1990-04-02',
    });
    expect(repo.statusCalls, 2);
    expect(title(t), 'Under review');
  });

  testWidgets('a hosted page is opened and the screen stays pending', (
    t,
  ) async {
    Uri? opened;
    var phase = KycPhase.unverified;
    final repo = FakeKyc(() async => info(phase, can: true));
    repo.onInit = () async {
      phase = KycPhase.pending;
      return const KycStart(widgetUrl: 'https://verify.example/session');
    };
    await pump(
      t,
      repo,
      opener: (u) async {
        opened = u;
        return true;
      },
    );
    await fill(t);
    await t.ensureVisible(find.text('Start verification'));
    await t.tap(find.text('Start verification'));
    await t.pump();
    await t.pump();
    expect(opened, Uri.parse('https://verify.example/session'));
    expect(title(t), 'Under review');
    expect(find.text('Open the verification page'), findsOneWidget);
  });

  testWidgets('an initialize refusal shows the server message', (t) async {
    final repo = FakeKyc(() async => info(KycPhase.unverified, can: true));
    repo.onInit = () async =>
        throw const KycFailure('Unsupported or missing idType.');
    await pump(t, repo);
    await fill(t);
    await t.ensureVisible(find.text('Start verification'));
    await t.tap(find.text('Start verification'));
    await t.pump();
    await t.pump();
    expect(find.text('Unsupported or missing idType.'), findsOneWidget);
    expect(title(t), 'Verify your identity');
  });

  testWidgets('offline during start says nothing was sent', (t) async {
    final repo = FakeKyc(() async => info(KycPhase.unverified, can: true));
    repo.onInit = () async => throw const KycOffline();
    await pump(t, repo);
    await fill(t);
    await t.ensureVisible(find.text('Start verification'));
    await t.tap(find.text('Start verification'));
    await t.pump();
    await t.pump();
    expect(find.textContaining('Nothing was sent'), findsOneWidget);
  });

  testWidgets('large text does not overflow the form', (t) async {
    await pump(
      t,
      FakeKyc(() async => info(KycPhase.unverified, can: true)),
      textScale: 2,
    );
    expect(t.takeException(), isNull);
  });

  group('ApiKycRepository', () {
    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async => null,
          );
    });
    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async => null,
          );
    });
    ApiKycRepository repoFor(http.Response Function(http.Request) h) =>
        ApiKycRepository(ApiClient(client: MockClient((r) async => h(r))));

    test('reads the status the server really sends', () async {
      late http.Request seen;
      final repo = repoFor((r) {
        seen = r;
        return http.Response(
          jsonEncode({
            'success': true,
            'kyc': {
              'status': 'REJECTED',
              'legalName': null,
              'idType': 'Passport',
              'idNumber': 'G00***45',
              'canReinitialize': true,
            },
          }),
          200,
        );
      });
      final s = await repo.status();
      expect(seen.url.path, endsWith('/kyc/status'));
      expect(s.phase, KycPhase.rejected);
      expect(s.canReinitialize, isTrue);
      expect(s.legalName, isNull);
      expect(s.maskedIdNumber, 'G00***45');
      expect(s.reason, isNull);
    });

    test('an unknown status is a failure, not a guess', () async {
      final repo = repoFor(
        (r) => http.Response(
          jsonEncode({
            'kyc': {'status': 'WHATEVER'},
          }),
          200,
        ),
      );
      expect(repo.status(), throwsA(isA<KycFailure>()));
    });

    test('initialize posts to /kyc/initialize, never /kyc/submit', () async {
      late http.Request seen;
      final repo = repoFor((r) {
        seen = r;
        return http.Response(
          jsonEncode({
            'success': true,
            'widgetUrl': null,
            'kycStatus': 'VERIFIED',
          }),
          200,
        );
      });
      final start = await repo.initialize(
        firstName: 'Ama',
        lastName: 'Mensah',
        idType: KycIdType.dl,
        idNumber: 'DL1',
        dob: '1990-04-02',
      );
      expect(seen.url.path, endsWith('/kyc/initialize'));
      expect(seen.url.path, isNot(contains('submit')));
      expect(jsonDecode(seen.body)['idType'], 'dl');
      expect(start.widgetUrl, isNull);
    });

    test('a 400 carries the server message', () async {
      final repo = repoFor(
        (r) => http.Response(
          jsonEncode({'success': false, 'message': 'KYC already verified.'}),
          400,
        ),
      );
      expect(
        repo.initialize(
          firstName: 'a',
          lastName: 'b',
          idType: KycIdType.dl,
          idNumber: '1',
          dob: '1990-01-01',
        ),
        throwsA(
          isA<KycFailure>().having(
            (e) => e.message,
            'message',
            'KYC already verified.',
          ),
        ),
      );
    });
  });
}
