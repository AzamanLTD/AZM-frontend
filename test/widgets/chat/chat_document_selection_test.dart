import 'dart:async';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_document_selection.dart';
import 'package:azaman/widgets/liquid/liquid_dropdown_menu.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fixed_tier_support.dart';

const mb = 1024 * 1024;
PlatformFile file(String name, {int size = 30, String? at}) =>
    PlatformFile(name: name, path: at ?? '/cache/$name', size: size);

void main() {
  test('all files are checked before a selection can be handed to chat', () {
    final one = file('Receipt.PDF', size: 25 * mb);
    final two = file('Items.csv', size: 25 * mb);
    final files = reviewChatDocuments([one, two]);
    expect(files.map((f) => f.mimeType), ['application/pdf', 'text/csv']);
    expect(files.map((f) => f.size), [25 * mb, 25 * mb]);
    expect(files.map((f) => f.caption), ['Receipt.PDF', 'Items.csv']);
    expect(files.every((f) => f.kind == MessageKind.document), isTrue);
    for (final invalid in [
      [one, two, file('large.docx')],
      [for (var i = 0; i < 6; i++) file('$i.txt')],
      [one, file('same.txt', at: one.path)],
      [one, file('large.txt', size: 25 * mb + 1)],
      [one, PlatformFile(name: 'offline.txt', size: 12)],
      [one, file('empty.doc', size: 0)],
      [one, file('invoice.pdf.exe')],
      [one, file('invoice\u202efdp.txt')],
      [one, file('folder/invoice.pdf')],
      [one, file('new\nline.csv')],
      [one, file('pdf')],
    ]) {
      expect(() => reviewChatDocuments(invalid), throwsFormatException);
    }
  });

  late List<PlatformFile> selection;
  late List<(String?, bool)> queued;
  late StateSetter rebuild;
  late int conversation;
  late int opens;
  final send = find.text('Send documents');
  void choose(WidgetTester tester) {
    final menu = tester.widget<LiquidDropdownMenu>(
      find.byType(LiquidDropdownMenu),
    );
    menu.items.singleWhere((item) => item.label == 'Document').onTap();
  }

  Future<void> open(
    WidgetTester tester, {
    Future<bool> Function(int)? enqueue,
  }) async {
    SharedPreferences.setMockInitialValues({});
    queued = [];
    conversation = 1;
    opens = 0;
    selection = [file('Lab.PDF'), file('Budget.csv'), file('Notes.txt')];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fixedTier(AzTier.still),
          chatDocumentPicker.overrideWithValue(() async {
            opens++;
            return selection;
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (_, update) {
                  rebuild = update;
                  return PremiumChatInput(
                    key: ValueKey(conversation),
                    onSendText: (_) {},
                    onTypingChanged: (_) {},
                    onSendFile: (_) => fail('Documents use the ordered queue'),
                    onQueueDocument: (item, first) async {
                      queued.add((item.caption, first));
                      if (enqueue == null) return true;
                      return enqueue(queued.length);
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a single file still goes directly into the chat', (
    tester,
  ) async {
    await open(tester);
    selection = [file('Notes.txt')];
    choose(tester);
    await tester.pumpAndSettle();
    expect(send, findsNothing);
    expect(queued, [('Notes.txt', true)]);
  });

  testWidgets('confirm once, enqueue in picker order, quote only the first', (
    tester,
  ) async {
    final gate = Completer<bool>();
    await open(tester, enqueue: (i) async => i == 1 ? await gate.future : true);
    choose(tester);
    choose(tester);
    await tester.pumpAndSettle();
    expect(opens, 1);
    expect(find.text('Lab.PDF\nBudget.csv\nNotes.txt'), findsOneWidget);
    expect(queued, isEmpty);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(queued, [('Lab.PDF', true)]);
    choose(tester);
    expect(opens, 1);
    gate.complete(true);
    await tester.pumpAndSettle();
    expect(queued, [
      ('Lab.PDF', true),
      ('Budget.csv', false),
      ('Notes.txt', false),
    ]);
  });

  testWidgets('an invalid last file and cancelling the review send nothing', (
    tester,
  ) async {
    await open(tester);
    selection.add(file('empty.csv', size: 0));
    choose(tester);
    await tester.pumpAndSettle();
    expect(send, findsNothing);
    expect(find.text('This document is empty.'), findsOneWidget);
    selection.removeLast();
    choose(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat_documents_cancel')));
    await tester.pumpAndSettle();
    expect(queued, isEmpty);
  });

  testWidgets('replacing a conversation closes the old review', (tester) async {
    await open(tester);
    choose(tester);
    await tester.pumpAndSettle();
    expect(send, findsOneWidget);
    rebuild(() => conversation++);
    await tester.pumpAndSettle();
    expect(send, findsNothing);
    expect(queued, isEmpty);
  });

  testWidgets('changing chat while a document is queued stops the rest', (
    tester,
  ) async {
    final gate = Completer<bool>();
    await open(tester, enqueue: (_) => gate.future);
    choose(tester);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();
    rebuild(() => conversation++);
    await tester.pumpAndSettle();
    gate.complete(true);
    await tester.pumpAndSettle();
    expect(queued, [('Lab.PDF', true)]);
  });

  testWidgets('a refusal stops the batch without resubmitting earlier files', (
    tester,
  ) async {
    await open(tester, enqueue: (i) async => i < 2);
    choose(tester);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(queued, [('Lab.PDF', true), ('Budget.csv', false)]);
  });
}
