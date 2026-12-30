import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/services/e2ee/e2ee_service.dart';
import 'package:azaman/services/e2ee/friend_consent.dart';
import 'package:azaman/services/e2ee/friend_transport.dart';
import 'package:azaman/widgets/chat/friend_consent_dialog.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Packet> _phone(String device) async {
  final algorithm = Ed25519();
  final key = await algorithm.newKeyPair();
  final signing = b64((await key.extractPublicKey()).bytes);
  final identity = (await newX25519Pair()).publicKeyB64;
  final signature = await algorithm.sign(
    utf8Bytes('$BIND_PREFIX|$identity|$signing'),
    keyPair: key,
  );
  return {
    'deviceId': device,
    'signingPublicKey': signing,
    'identityPublicKey': identity,
    'identityBindingSignature': b64(signature.bytes),
  };
}

Future<FriendReview> _review({bool consented = false}) async {
  final mine = await _phone('device-a');
  return FriendReview.read(
    {
      'accountId': 1,
      'peerId': 2,
      'friendshipId': 'thread',
      'enabled': true,
      'device': mine,
      'peerDevice': await _phone('device-b'),
      'consented': consented,
      'peerConsented': false,
      'ready': false,
      'required': consented,
    },
    1,
    2,
    'thread',
    mine,
  );
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  const confirm = ValueKey('friend-consent-confirm');
  const check = ValueKey('friend-fingerprints-match');
  late FriendReview review, waiting;
  setUpAll(() async {
    review = await _review();
    waiting = await _review(consented: true);
  });
  Future<List<bool>> open(WidgetTester tester, FriendReview details) async {
    final replies = <bool>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => replies.add(
                  await showFriendConsentDialog(context, details),
                ),
                child: const Text('Review'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    return replies;
  }

  testWidgets(
    'both fingerprints must be explicitly compared before confirming',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final replies = await open(tester, review);
      expect(find.text(review.mine.fingerprint), findsOneWidget);
      expect(find.text(review.theirs.fingerprint), findsOneWidget);
      expect(find.textContaining('No backups'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(confirm)).onPressed,
        isNull,
      );
      await _tap(tester, find.byKey(check));
      expect(replies, isEmpty);
      await _tap(tester, find.byKey(confirm));
      expect(replies, [true]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a changed phone takes priority over a waiting receipt', (
    tester,
  ) async {
    final first = await open(
      tester,
      waiting.withChange(PhoneChange.afterApproval),
    );
    expect(find.textContaining('identity changed'), findsOneWidget);
    expect(find.textContaining('Waiting for your friend'), findsNothing);
    expect(tester.widget<FilledButton>(find.byKey(confirm)).onPressed, isNull);
    await _tap(tester, find.text('Close'));
    expect(first, [false]);

    final locked = await open(
      tester,
      waiting.withChange(PhoneChange.afterSession),
    );
    expect(find.textContaining('Sending is paused'), findsOneWidget);
    expect(find.textContaining('Waiting for your friend'), findsNothing);
    expect(find.byKey(check), findsNothing);
    expect(find.byKey(confirm), findsNothing);
    await _tap(tester, find.text('Close'));
    expect(locked, [false]);
  });

  testWidgets(
    'dismissal is not consent and reconfirming also needs comparison',
    (tester) async {
      final replies = await open(tester, review);
      await _tap(tester, find.byKey(check));
      await _tap(tester, find.text('Cancel'));
      expect(replies, [false]);
      final existing = await open(tester, waiting);
      expect(find.byKey(check), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(confirm)).onPressed,
        isNull,
      );
      expect(find.textContaining('Waiting for your friend'), findsOneWidget);
      await _tap(tester, find.byKey(check));
      await _tap(tester, find.byKey(confirm));
      expect(existing, [true]);
    },
  );
}
