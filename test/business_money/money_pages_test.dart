// The money of a month and what it went to: what is left beside the month
// before, an expense written down once with its paper sent after it, and what
// may be taken back.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:azaman/business_money/expense_screen.dart';
import 'package:azaman/business_money/expense_steps.dart';
import 'package:azaman/business_money/money_data.dart';
import 'package:azaman/business_money/money_screen.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

/// A Friday, at noon in Ghana.
final _now = DateTime.utc(2026, 12, 25, 12);

/// One red dot, as a PNG.
final _dot = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==',
);

const _kinds = [
  {'key': 'GOODS', 'name': 'Goods and supplies'},
  {'key': 'TRANSPORT', 'name': 'Transport and fuel'},
  {'key': 'WAGES', 'name': 'Wages'},
  {'key': 'OTHER', 'name': 'Something else'},
];

Json _row(String id, {Json more = const {}}) => {
  'id': id,
  'at': '2026-12-24T12:00:00.000Z',
  'name': 'Transport and fuel',
  'note': 'Taxi to the market',
  'amountGhs': '45.50',
  'byHand': true,
  'by': 'Ama',
  'hasPhoto': false,
  'takenBack': false,
  ...more,
};

class _Server extends BusinessServer {
  _Server({super.rights, super.owner, this.money = const {}, this.rows});

  Json money;
  List<Json>? rows;
  final asked = <(String, Map<String, String>)>[];

  /// The answer of the next write is lost on the way back.
  bool loseAnswer = false;
  final written = <String, Json>{};

  @override
  String get kind => 'RETAIL';

  @override
  Answer read(String path, Map<String, String> query) {
    asked.add((path, query));
    if (path == '/finance/month') {
      return (
        200,
        {
          'success': true,
          'money': {
            'month': query['month'],
            'inProgress': query['month'] == '2026-12',
            'inGhs': '900.00',
            'outGhs': '350.00',
            'leftGhs': '550.00',
            'before': {
              'month': '2026-11',
              'inGhs': '400.00',
              'outGhs': '300.00',
              'leftGhs': '100.00',
            },
            'spentOn': [
              {'name': 'Rent', 'amountGhs': '300.00'},
              {'name': 'Transport and fuel', 'amountGhs': '50.00'},
            ],
            'notInCedis': 0,
            ...money,
          },
        },
      );
    }
    if (path == '/finance/spending') {
      if (query['after'] != null) {
        return (
          200,
          {
            'success': true,
            'spending': [_row('old')],
            'kinds': _kinds,
            'more': false,
          },
        );
      }
      return (
        200,
        {
          'success': true,
          'spending': rows ?? [_row('e1')],
          'kinds': _kinds,
          'more': rows == null,
        },
      );
    }
    if (path.endsWith('/photo')) {
      return (
        200,
        {'success': true, 'mime': 'image/png', 'image': base64Encode(_dot)},
      );
    }
    return (404, {'message': 'Not here'});
  }

  @override
  Answer act(String method, String path, Json body) {
    if (method == 'DELETE') return (200, {'success': true});
    final row = written.putIfAbsent(
      body['localId'] as String,
      () => _row(
        'new',
        more: {
          'amountGhs': body['amountGhs'],
          'name': _kinds.firstWhere((k) => k['key'] == body['kind'])['name'],
          'note': body['note'],
          'at': '${body['date']}T12:00:00.000Z',
        },
      ),
    );
    if (loseAnswer) {
      loseAnswer = false;
      return (500, {'success': false, 'message': 'Try again.'});
    }
    return (201, {'success': true, 'expense': row});
  }
}

/// Pictures go out in a way the stand-in server does not see.
class _Api extends MoneyApi {
  _Api(_Server server, this.sent, {this.fails = false})
    : super(server.client, 'b1');

  final List<(String, Uint8List)> sent;
  final bool fails;

  @override
  Future<void> sendPhoto(String id, Uint8List bytes) async {
    if (fails) throw const FormatException('The picture did not arrive.');
    sent.add((id, bytes));
  }
}

String _words(WidgetTester tester, String key) =>
    tester.widget<Text>(byKey(key)).data!.replaceAll('\u00a0', ' ');

void main() {
  late File picture;
  final sent = <(String, Uint8List)>[];

  setUpAll(() {
    picture = File(
      '${Directory.systemTemp.createTempSync('money').path}/paper.png',
    )..writeAsBytesSync(_dot);
  });
  tearDownAll(() => picture.parent.deleteSync(recursive: true));
  setUp(sent.clear);

  Future<void> open(
    WidgetTester tester,
    _Server server, {
    Widget? page,
    bool pictureFails = false,
    double text = 1,
    Size size = const Size(390, 844),
  }) => showPage(
    tester,
    server,
    page ?? const MoneyScreen(businessId: 'b1'),
    text: text,
    size: size,
    more: [
      azClockProvider.overrideWithValue(() => _now),
      moneyApiProvider.overrideWith(
        (ref, id) => _Api(server, sent, fails: pictureFails),
      ),
    ],
  );

  Widget steps() => ExpenseSteps(
    businessId: 'b1',
    kinds: [for (final k in _kinds) (key: k['key']!, name: k['name']!)],
    photograph: (_, _) async => picture,
  );

  Future<void> toMore(
    WidgetTester tester, {
    String amount = '45.5',
    String kind = 'TRANSPORT',
  }) async {
    await typeIn(tester, 'expense-amount', amount);
    await tapKey(tester, 'expense-next');
    await tapKey(tester, 'kind-$kind');
  }

  Future<void> addPicture(WidgetTester tester) async {
    await tapKey(tester, 'expense-photo');
    await tester.runAsync(() async {
      await tester.tap(byKey('paper-camera'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    });
    await settle(tester);
  }

  testWidgets('what is left stands beside the month before, up to this day', (
    tester,
  ) async {
    final server = _Server();
    await open(tester, server);
    expect(server.asked.first.$2['month'], '2026-12');
    expect(_words(tester, 'money-title'), 'December');
    expect(find.text('Net recorded so far'), findsOneWidget);
    expect(find.text('Recorded takings'), findsOneWidget);
    expect(find.text('Recorded expenses'), findsOneWidget);
    expect(
      _words(tester, 'money-whose'),
      'What is written down here. Azaman does not hold this money.',
    );
    expect(_words(tester, 'money-left'), 'GH₵ 550.00');
    expect(
      _words(tester, 'money-beside'),
      'GH₵ 450.00 more than November by this day',
    );
    expect(find.text('Taxi to the market'), findsOneWidget);
    await tapKey(tester, 'money-before');
    expect(_words(tester, 'money-title'), 'November');
    expect(find.text('Net recorded'), findsOneWidget);
    expect(server.asked.last.$2['month'], '2026-11');
    expect(_words(tester, 'money-beside'), 'GH₵ 450.00 more than October');
  });

  testWidgets('below zero has its minus; not known is a dash, never 0', (
    tester,
  ) async {
    await open(tester, _Server(money: {'leftGhs': '-20.00'}));
    expect(_words(tester, 'money-left'), '−GH₵ 20.00');
    expect(
      _words(tester, 'money-beside'),
      'GH₵ 120.00 less than November by this day',
    );
    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      _Server(
        money: {
          'inGhs': null,
          'outGhs': null,
          'leftGhs': null,
          'spentOn': <Json>[],
        },
        rows: const [],
      ),
    );
    expect(_words(tester, 'money-left'), '—');
    expect(_words(tester, 'money-beside'), 'You were not on Azaman yet');
    expect(find.textContaining('0.00'), findsNothing);
  });

  testWidgets('the first month has nothing to stand beside', (tester) async {
    await open(
      tester,
      _Server(
        money: {
          'before': {'inGhs': null, 'outGhs': null, 'leftGhs': null},
        },
      ),
    );
    expect(_words(tester, 'money-beside'), 'Your first month on Azaman');
  });

  testWidgets('older ones follow from the last one shown', (tester) async {
    final server = _Server();
    await open(tester, server);
    await tapKey(tester, 'money-more');
    expect(server.asked.last.$2['after'], 'e1');
    expect(byKey('expense-old'), findsOneWidget);
    expect(byKey('money-more'), findsNothing);
  });

  testWidgets('who may only look is offered nothing to do', (tester) async {
    final server = _Server(owner: false, rights: const ['finance.view']);
    await open(tester, server);
    expect(byKey('money-write'), findsNothing);
    await tapKey(tester, 'expense-e1');
    expect(_words(tester, 'expense-figure'), 'GH₵ 45.50');
    expect(find.text('Ama'), findsOneWidget);
    expect(byKey('expense-back'), findsNothing);
    expect(byKey('expense-photo'), findsNothing);
  });

  testWidgets('one question at a time, and it is written down as asked', (
    tester,
  ) async {
    final server = _Server();
    await open(tester, server);
    await tapKey(tester, 'money-write');
    expect(find.text('How much did you pay?'), findsOneWidget);
    // Nothing is no amount.
    await typeIn(tester, 'expense-amount', '0');
    await tapKey(tester, 'expense-next');
    expect(find.text('What was it for?'), findsNothing);
    await toMore(tester);
    await typeIn(tester, 'expense-note', ' Taxi ');
    await tapKey(tester, 'expense-save');
    expect(server.last.body, {
      'localId': isA<String>(),
      'amountGhs': '45.50',
      'kind': 'TRANSPORT',
      'date': '2026-12-25',
      'note': 'Taxi',
    });
    expect(find.textContaining('Written down: GH₵'), findsOneWidget);
    expect(byKey('money-left'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('something else needs words', (tester) async {
    final server = _Server();
    await open(tester, server, page: steps());
    await toMore(tester, kind: 'OTHER');
    await tapKey(tester, 'expense-save');
    expect(server.said, isEmpty);
    await typeIn(tester, 'expense-note', 'A gift');
    await tapKey(tester, 'expense-save');
    expect(server.said, hasLength(1));
  });

  testWidgets('the paper follows the expense', (tester) async {
    final server = _Server();
    await open(tester, server, page: steps());
    await toMore(tester);
    await addPicture(tester);
    expect(find.text('Picture of the paper'), findsOneWidget);
    await tapKey(tester, 'expense-save');
    expect(server.said, hasLength(1));
    expect(sent.single.$1, 'new');
    expect(sent.single.$2, _dot);
  });

  testWidgets(
    'a picture that does not arrive never loses the expense, and its page opens',
    (tester) async {
      final server = _Server();
      await open(tester, server, pictureFails: true);
      await tester.runAsync(() async {});
      final page = tester.state<NavigatorState>(find.byType(Navigator).first);
      page.push(MaterialPageRoute<void>(builder: (_) => steps()));
      await settle(tester);
      await toMore(tester);
      await addPicture(tester);
      await tapKey(tester, 'expense-save');
      expect(server.said, hasLength(1));
      expect(
        find.textContaining('The expense is written down. The picture was not'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a second try after a lost answer is the same expense', (
    tester,
  ) async {
    final server = _Server()..loseAnswer = true;
    await open(tester, server);
    await tapKey(tester, 'money-write');
    await toMore(tester);
    await tapKey(tester, 'expense-save');
    expect(byKey('expense-error'), findsOneWidget);
    // Changed before the second try: the books hold what was asked first.
    await tester.pageBack();
    await settle(tester);
    await tester.pageBack();
    await settle(tester);
    await typeIn(tester, 'expense-amount', '99');
    await tapKey(tester, 'expense-next');
    await tapKey(tester, 'kind-TRANSPORT');
    await tapKey(tester, 'expense-save');
    expect(server.said, hasLength(2));
    expect(server.said[0].body['localId'], server.said[1].body['localId']);
    expect(find.textContaining('Your first try had arrived'), findsOneWidget);
    expect(_words(tester, 'expense-figure'), 'GH₵ 45.50');
  });

  testWidgets('taken back after one clear question', (tester) async {
    final server = _Server();
    await open(tester, server);
    await tapKey(tester, 'expense-e1');
    await tapKey(tester, 'expense-back');
    expect(server.said, isEmpty);
    await tapKey(tester, 'expense-save');
    expect(server.last.method, 'DELETE');
    expect(server.last.path, '/finance/spending/e1');
    expect(byKey('money-left'), findsOneWidget);
  });

  testWidgets('what Azaman wrote, and what was taken back, offer nothing', (
    tester,
  ) async {
    final server = _Server(
      rows: [
        _row('wage', more: {'byHand': false, 'by': null, 'name': 'Wages'}),
        _row('gone', more: {'takenBack': true}),
      ],
    );
    await open(tester, server);
    expect(find.textContaining('Taken back'), findsOneWidget);
    await tapKey(tester, 'expense-wage');
    expect(find.textContaining('Azaman wrote this'), findsOneWidget);
    expect(byKey('expense-back'), findsNothing);
    await tester.pageBack();
    await settle(tester);
    await tapKey(tester, 'expense-gone');
    expect(byKey('expense-back'), findsNothing);
  });

  testWidgets('the paper is asked for only when its expense is opened', (
    tester,
  ) async {
    final server = _Server(
      rows: [
        _row('e1', more: {'hasPhoto': true}),
      ],
    );
    await open(tester, server);
    bool asked() => server.asked.any((a) => a.$1.endsWith('/photo'));
    expect(asked(), isFalse);
    await tapKey(tester, 'expense-e1');
    expect(asked(), isTrue);
    expect(byKey('expense-paper'), findsOneWidget);
  });

  testWidgets('nothing breaks on a small phone with large words', (
    tester,
  ) async {
    const small = Size(320, 640);
    await open(tester, _Server(), text: 2, size: small);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await open(tester, _Server(), page: steps(), text: 2, size: small);
    await toMore(tester);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      _Server(),
      page: ExpenseScreen(
        businessId: 'b1',
        expense: Expense.read(_row('e1', more: {'hasPhoto': true}))!,
      ),
      text: 2,
      size: small,
    );
    expect(tester.takeException(), isNull);
  });
}
