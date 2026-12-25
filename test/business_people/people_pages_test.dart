// The people of a business: a list without codes, one question at a time, only
// what the viewer may do, words before every change, the person's own proof for
// acts that reach far, and nothing called done before the server answered.

import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_people/people_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/business_people_server.dart';
import '../support/secure_storage_stub.dart';
import '../support/unlock_test_support.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key).last);
  await tester.pump();
  await tester.tap(_key(key).last);
  await _settle(tester);
}

Future<FakePhone> _pump(
  WidgetTester tester,
  BusinessPeopleServer server, {
  bool unlocks = true,
  double text = 1,
  Size size = const Size(390, 844),
}) async {
  stubSecureStorage(token: 'signed-in');
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final lock = FakePhone(answer: unlocks);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(server.client),
        phoneLockProvider.overrideWithValue(lock),
        appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: const PeopleScreen(businessId: 'b1'),
      ),
    ),
  );
  await _settle(tester);
  return lock;
}

BusinessPeopleServer _team({
  bool owner = true,
  List<String> rights = const [],
}) => BusinessPeopleServer(
  [
    personJson('p1', 'Ama'),
    personJson(
      'p2',
      'Kojo',
      role: 'CASHIER',
      rights: ['orders.view'],
      atWork: true,
    ),
    personJson('p3', 'Yaw', status: 'TERMINATED'),
    personJson(
      'p4',
      'Efua',
      role: 'ACCOUNTANT',
      rights: ['orders.view', 'payroll.process', 'employees.permissions'],
    ),
  ],
  owner: owner,
  rights: rights,
);

void main() {
  testWidgets('the list: at work first, jobs in words, who left is folded', (
    tester,
  ) async {
    final server = _team();
    await _pump(tester, server);
    expect(find.text('Kojo'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Kojo')).dy,
      lessThan(tester.getTopLeft(find.text('Ama')).dy),
    );
    expect(find.textContaining('Waiter'), findsOneWidget);
    expect(find.textContaining('WAITER'), findsNothing);
    expect(find.text('Yaw'), findsNothing);
    await _tap(tester, 'people-left');
    expect(find.text('Yaw'), findsOneWidget);
    expect(server.headers.every((h) => h.values.contains('b1')), isTrue);
  });

  testWidgets(
    'a job changes only after its words, and the server is asked once',
    (tester) async {
      final server = _team();
      final lock = await _pump(tester, server);
      await _tap(tester, 'person-p1');
      await _tap(tester, 'person-job');
      // A kitchen has no housekeeper until asked for.
      expect(_key('job-HOUSEKEEPER'), findsNothing);
      await _tap(tester, 'job-CASHIER');
      await _tap(tester, 'job-next');
      expect(find.text('Ama becomes a Cashier'), findsOneWidget);
      expect(find.text('Work on orders'), findsOneWidget);
      expect(find.text('See the tables'), findsOneWidget);
      expect(server.said, isEmpty);
      await _tap(tester, 'job-save');
      expect(server.said, hasLength(1));
      expect(server.said.single.$1, 'PATCH');
      expect(server.said.single.$2, '/p1/role');
      expect(server.said.single.$3, {'role': 'CASHIER', 'rightsVersion': 'v1'});
      // An ordinary job asks for no proof.
      expect(lock.asked, 0);
    },
  );

  testWidgets('a job over money asks who holds the phone, and no is no', (
    tester,
  ) async {
    final server = _team();
    final lock = await _pump(tester, server, unlocks: false);
    await _tap(tester, 'person-p1');
    await _tap(tester, 'person-job');
    await _tap(tester, 'job-ACCOUNTANT');
    await _tap(tester, 'job-next');
    await _tap(tester, 'job-save');
    expect(lock.asked, greaterThan(0));
    expect(server.said, isEmpty);
  });

  testWidgets('rights: a part, its switches, the words, then one save', (
    tester,
  ) async {
    final server = _team();
    await _pump(tester, server);
    await _tap(tester, 'person-p1');
    await _tap(tester, 'person-rights');
    expect(find.text('Some'), findsOneWidget);
    // Rooms are no part of a kitchen, and she holds none.
    expect(_key('rights-ROOMS'), findsNothing);
    await _tap(tester, 'rights-ORDERS');
    await _tap(tester, 'right-orders.manage');
    await _tap(tester, 'rights-back');
    await _tap(tester, 'rights-review');
    expect(server.said, isEmpty);
    await _tap(tester, 'rights-save');
    expect(server.said.single.$2, '/p1/permissions');
    expect(server.said.single.$3['permissions'], [
      'orders.manage',
      'orders.view',
      'restaurant.floor.view',
    ]);
  });

  testWidgets('somebody else saved first: nothing of ours is kept', (
    tester,
  ) async {
    final server = _team();
    await _pump(tester, server);
    await _tap(tester, 'person-p1');
    await _tap(tester, 'person-rights');
    await _tap(tester, 'rights-ORDERS');
    await _tap(tester, 'right-orders.manage');
    server.people['p1'] = {...server.people['p1']!, 'rightsVersion': 'v9'};
    await _tap(tester, 'rights-back');
    await _tap(tester, 'rights-review');
    await _tap(tester, 'rights-save');
    expect(_key('rights-error'), findsOneWidget);
    expect(_key('rights-review'), findsNothing);
    expect(
      server.people['p1']!['permissions'],
      isNot(contains('orders.manage')),
    );
  });

  testWidgets('removing says what happens, asks for proof, then does it', (
    tester,
  ) async {
    final server = _team();
    final lock = await _pump(tester, server);
    await _tap(tester, 'person-p2');
    await _tap(tester, 'person-stop');
    await _tap(tester, 'leave-remove');
    await _tap(tester, 'leave-next');
    await _tap(tester, 'leave-why-Season over');
    await _tap(tester, 'leave-next');
    expect(
      find.text('They are at work. Their shift is closed now.'),
      findsOneWidget,
    );
    expect(
      find.text('3 planned shifts become open for others.'),
      findsOneWidget,
    );
    expect(server.said, isEmpty);
    await _tap(tester, 'leave-do');
    expect(lock.asked, 1);
    expect(server.said.single.$1, 'DELETE');
    expect(server.said.single.$3, {'reason': 'Season over'});
  });

  testWidgets('a pause needs no proof and can be taken back', (tester) async {
    final server = _team();
    final lock = await _pump(tester, server);
    await _tap(tester, 'person-p1');
    await _tap(tester, 'person-stop');
    await _tap(tester, 'leave-pause');
    await _tap(tester, 'leave-next');
    expect(find.text('Their 3 planned shifts stay.'), findsOneWidget);
    await _tap(tester, 'leave-do');
    expect(lock.asked, 0);
    await _tap(tester, 'person-resume');
    expect(server.said.map((s) => s.$3['status']), ['SUSPENDED', 'ACTIVE']);
  });

  testWidgets('a lost answer is never called done', (tester) async {
    final server = _team();
    await _pump(tester, server);
    await _tap(tester, 'person-p1');
    await _tap(tester, 'person-stop');
    await _tap(tester, 'leave-pause');
    await _tap(tester, 'leave-next');
    server.before = (r) async =>
        r.method == 'PATCH' ? throw http.ClientException('gone') : null;
    await _tap(tester, 'leave-do');
    expect(_key('leave-error'), findsOneWidget);
    expect(find.textContaining('is paused'), findsNothing);
  });

  testWidgets('a manager sees no button the server would refuse', (
    tester,
  ) async {
    final server = _team(
      owner: false,
      rights: ['employees.view', 'orders.view', 'restaurant.floor.view'],
    );
    await _pump(tester, server);
    expect(_key('people-add'), findsNothing);
    await _tap(tester, 'person-p1');
    expect(_key('person-stop'), findsNothing);
    expect(find.text('Pay'), findsNothing);
    await tester.pageBack();
    await _settle(tester);
    await _tap(tester, 'person-p4');
    expect(find.text('Only the owner can change this person.'), findsOneWidget);
  });

  testWidgets('days off are answered one at a time on top of the list', (
    tester,
  ) async {
    final server = _team()
      ..daysOff = [
        {
          'id': 't1',
          'startDate': '2027-01-04T00:00:00.000Z',
          'endDate': '2027-01-06T00:00:00.000Z',
          'reason': 'A wedding',
          'employee': {
            'user': {'username': 'ama', 'displayName': 'Ama'},
          },
        },
      ];
    await _pump(tester, server);
    expect(find.text('Ama asks for days off'), findsOneWidget);
    await _tap(tester, 'days-off-yes');
    expect(server.said.single.$2, '/time-off/t1/approve');
    expect(find.text('Ama asks for days off'), findsNothing);
  });

  testWidgets('adding: the name, the job, then one request', (tester) async {
    final server = _team();
    await _pump(tester, server);
    await _tap(tester, 'people-add');
    await tester.enterText(_key('job-name'), 'kwame');
    await tester.pump();
    await _tap(tester, 'job-next');
    await _tap(tester, 'job-WAITER');
    await _tap(tester, 'job-next');
    await _tap(tester, 'job-save');
    expect(server.said.single.$3, {'azmId': 'kwame', 'role': 'WAITER'});
  });

  testWidgets('pay is sent in cedis, exactly as typed', (tester) async {
    final server = _team();
    await _pump(tester, server);
    await _tap(tester, 'person-p1');
    expect(find.text('Not set'), findsOneWidget);
    await _tap(tester, 'person-pay');
    await _tap(tester, 'pay-hour');
    await _tap(tester, 'pay-next');
    await tester.enterText(_key('pay-amount'), '15.5');
    await tester.pump();
    await _tap(tester, 'pay-save');
    expect(server.said.single.$3, {
      'payrollType': 'HOURLY',
      'hourlyRateGhs': '15.50',
    });
    expect(find.textContaining('15.50 an hour'), findsWidgets);
  });

  for (final size in const [Size(320, 640), Size(390, 844)]) {
    testWidgets('large words fit on ${size.width.round()} wide', (
      tester,
    ) async {
      await _pump(tester, _team(), text: 2, size: size);
      await _tap(tester, 'person-p1');
      await _tap(tester, 'person-job');
      await _tap(tester, 'job-CASHIER');
      await _tap(tester, 'job-next');
      expect(tester.takeException(), isNull);
    });
  }

  test('a manager stands above those who hold no more and lead nobody', () {
    const manager = Hands(
      businessName: '',
      kind: 'RETAIL',
      isOwner: false,
      rights: {'orders.view', 'orders.manage'},
    );
    Person person(Set<String> rights) => Person(
      id: 'x',
      userId: 1,
      name: 'X',
      role: 'STAFF',
      state: PersonState.working,
      rights: rights,
    );
    expect(manager.above(person({'orders.view'})), isTrue);
    expect(manager.above(person({'payroll.process'})), isFalse);
    expect(manager.above(person({'employees.permissions'})), isFalse);
  });
}
