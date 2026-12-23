import 'package:azaman/azaman_id/chat_identity.dart';
import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repo implements AzamanIdRepository {
  final calls = <String>[];
  @override
  Future<AzamanIdScanned> lookup(String number) async {
    calls.add(number);
    return AzamanIdScanned(number: number, name: 'Kojo');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'explicit contact tags are distinct from emails, links and partial IDs',
    () {
      expect(
        chatIdentities(
          'Meet @AZM123456789, @azm-123-456-789 and (@AZM-111222333).',
        ),
        ['AZM-123456789', 'AZM-111222333'],
      );
      expect(
        chatIdentities(
          'x@AZM123456789 @AZM1234567899 @AZM1234 https://example.org/@AZM-123456789',
        ),
        isEmpty,
      );
    },
  );
  testWidgets('a profile lookup only happens after a tap', (t) async {
    final repo = _Repo();
    await t.pumpWidget(
      ProviderScope(
        overrides: [azamanIdRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: Scaffold(body: ChatIdentity('AZM-123456789', Colors.black)),
        ),
      ),
    );
    expect(repo.calls, isEmpty);
    await t.tap(find.text('View @AZM-123456789'));
    await t.pumpAndSettle();
    expect(repo.calls, ['AZM-123456789']);
    expect(find.text('Kojo'), findsOneWidget);
    expect(find.textContaining('Add friend'), findsOneWidget);
  });
}
