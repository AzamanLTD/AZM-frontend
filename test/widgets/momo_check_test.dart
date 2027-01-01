import 'dart:async';

import 'package:azaman/external_payments/external_payments_api.dart';
import 'package:azaman/widgets/momo_check.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Lookup implements ExternalPaymentsApi {
  final calls = <String>[];
  final reply = Completer<String>();

  @override
  Future<String> registeredName(String network, String number) {
    calls.add('$network/$number');
    return reply.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'saved MoMo checks never silently drop a second number or extension',
    (t) async {
      final api = _Lookup();
      for (final number in [
        '0241234567/0551234567',
        '0241234567 ext 2',
        '0301234567',
        '024abc1234567',
        '+233 24 123 4567',
      ]) {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CurrentMomoName(
                method: ReceivingMethod(
                  channel: 'MOMO',
                  provider: 'MTN',
                  accountName: 'Test',
                  accountNumber: number,
                ),
                api: api,
              ),
            ),
          ),
        );
        await t.pump();
        if (!number.startsWith('+')) {
          expect(find.textContaining('Name not confirmed'), findsOneWidget);
          expect(api.calls, isEmpty);
        }
      }
      expect(api.calls, ['MTN/0241234567']);
      api.reply.complete('Test');
      await t.pumpAndSettle();
      expect(find.text('Registered name matches'), findsOneWidget);
    },
  );

  testWidgets('a replacement input cannot inherit a late MoMo match', (
    t,
  ) async {
    final api = _Lookup();
    final first = TextEditingController(text: '0241234567');
    final second = TextEditingController(text: '0551234567');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    MomoMatch? match;
    Future<void> show(TextEditingController input) => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MomoCheck(
            controller: input,
            api: api,
            onMatch: (value) => match = value,
          ),
        ),
      ),
    );
    await show(first);
    await t.tap(find.text('MTN'));
    await show(second);
    api.reply.complete('Previous recipient');
    await t.pumpAndSettle();
    expect(match, isNull);
    expect(find.textContaining('Previous recipient'), findsNothing);
    second.clear();
    await t.pump();
    expect(find.text('MTN'), findsNothing);
  });
}
