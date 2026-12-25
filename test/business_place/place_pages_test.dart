// The place of a business, run from the phone: one missing thing at a time,
// hours that cannot be half said, a pin only where somebody put it, and papers
// that say why they were refused.

import 'dart:io';

import 'package:azaman/business_place/hours_screen.dart';
import 'package:azaman/business_place/papers_screen.dart';
import 'package:azaman/business_place/place_data.dart';
import 'package:azaman/business_place/place_screen.dart';
import 'package:azaman/business_place/place_steps.dart';
import 'package:azaman/business_place/tables_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../support/business_page_harness.dart';

Json _branch(
  String id, {
  String name = 'Osu',
  bool pin = true,
  Object? week = const {'mon': '08:00-22:00', 'sun': 'closed'},
  bool running = true,
  String openState = 'open',
  List<Json> special = const [],
  List<Json> tables = const [],
}) => {
  'id': id,
  'label': name,
  'address': '12 Oxford Street',
  'phoneNumber': null,
  // As the database sends a decimal: text.
  'latitude': pin ? '5.5571' : null,
  'longitude': pin ? '-0.1818' : null,
  'operatingHours': week,
  'isPrimary': true,
  'isActive': running,
  'openState': openState,
  'specialDays': special,
  'tables': tables,
};

class _Place extends BusinessServer {
  _Place({this.kind = 'FOOD_BEVERAGE', super.rights, super.owner});

  @override
  final String kind;

  @override
  Json facts = {'logoUrl': 'https://x.test/logo.png', 'kybStatus': 'PENDING'};
  List<Json> branches = [_branch('l1')];
  List<Json> documents = [];

  @override
  Answer read(String path, Map<String, String> query) => switch (path) {
    '/business/locations' => (200, {'success': true, 'locations': branches}),
    '/business/kyb/status' => (
      200,
      {
        'success': true,
        'kybStatus': facts['kybStatus'],
        'documents': documents,
      },
    ),
    '/restaurant/tables/t1/qr' => (
      200,
      {
        'success': true,
        'qr': {'url': 'https://azaman.tech/t/abc'},
      },
    ),
    _ => (404, {'success': false, 'message': 'No $path'}),
  };

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/pause') facts = {...facts, 'isPausedByOwner': body['paused']};
    if (path == '/business/profile') facts = {...facts, ...body};
    if (path == '/business/locations/l1') {
      branches = [
        {...branches.first, ...body},
      ];
    }
    return (200, {'success': true});
  }
}

class _Uploads extends BusinessService {
  String? folder;

  @override
  Future<String> uploadBusinessImage(
    File file, {
    String folder = 'products',
    Map<String, String>? headers,
  }) async {
    this.folder = folder;
    return 'https://x.test/paper.jpg';
  }
}

const _page = PlaceScreen(businessId: 'b1');

Widget _map(LatLng at, ValueChanged<LatLng> moved, bool dark) => TextButton(
  key: const ValueKey('map'),
  onPressed: () => moved(const LatLng(5.6512345678, -0.1)),
  child: Text('${at.latitude}'),
);

void main() {
  testWidgets('only the first missing thing is said', (tester) async {
    final server = _Place()
      ..facts = const {}
      ..branches = [];
    await showPage(tester, server, _page);
    expect(byKey('place-missing'), findsOneWidget);
    expect(find.text('Say where you are'), findsOneWidget);
    expect(find.text('Add your logo'), findsNothing);
  });

  testWidgets('a branch off the map, then one without hours, is said', (
    tester,
  ) async {
    final server = _Place()..branches = [_branch('l1', pin: false, week: null)];
    await showPage(tester, server, _page);
    expect(find.text('Put Osu on the map'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    server.branches = [_branch('l1', week: null, openState: 'unknown')];
    await showPage(tester, server, _page);
    expect(find.text('Say when you are open'), findsOneWidget);
    expect(find.text('No hours'), findsOneWidget);
  });

  testWidgets('nothing missing, nothing said', (tester) async {
    await showPage(tester, _Place(), _page);
    expect(byKey('place-missing'), findsNothing);
    expect(find.text('Open now'), findsOneWidget);
    expect(find.text('Being checked'), findsOneWidget);
  });

  testWidgets('closing for now asks first, opening again does not', (
    tester,
  ) async {
    final server = _Place();
    await showPage(tester, server, _page);
    await tapKey(tester, 'place-open');
    expect(server.said, isEmpty);
    await tester.tap(find.text('Close for now').last);
    await settle(tester);
    expect(server.last.path, '/pause');
    expect(server.last.body, {'paused': true});
    expect(
      find.text('Closed for now: nobody can find you, order or book'),
      findsOneWidget,
    );
    await tapKey(tester, 'place-open');
    expect(server.last.body, {'paused': false});
  });

  testWidgets('a name is changed alone, and the server answers for it', (
    tester,
  ) async {
    final server = _Place()..refuse = (400, 'NAME', 'That name is taken.');
    await showPage(tester, server, _page);
    await tapKey(tester, 'place-more');
    await tapKey(tester, 'place-name');
    await typeIn(tester, 'fact', 'Auntie Muni');
    await tapKey(tester, 'fact-save');
    expect(find.text('That name is taken.'), findsOneWidget);
    await tapKey(tester, 'fact-save');
    expect(server.last.method, 'PATCH');
    expect(server.last.body, {'businessName': 'Auntie Muni'});
    expect(find.text('Auntie Muni'), findsWidgets);
  });

  testWidgets('one answer fills an empty week; later days change alone', (
    tester,
  ) async {
    final server = _Place()..branches = [_branch('l1', week: null)];
    await showPage(tester, server, _page);
    await tapKey(tester, 'place-missing');
    await tapKey(tester, 'on-Sun');
    await tapKey(tester, 'day-save');
    expect(server.last.body['operatingHours'], {
      for (final d in weekDays)
        if (d != 'sun') d: '08:00-20:00',
    });

    await tapKey(tester, 'branch-l1');
    await tapKey(tester, 'branch-hours');
    await tapKey(tester, 'hours-sun');
    expect(find.text('When are you open on Sunday?'), findsOneWidget);
    await tapKey(tester, 'day-closed');
    await tapKey(tester, 'day-save');
    final week = server.last.body['operatingHours'] as Map;
    expect(week['sun'], 'closed');
    expect(week['mon'], '08:00-20:00');
  });

  testWidgets('the same time twice is no opening time', (tester) async {
    final server = _Place()
      ..branches = [
        _branch('l1', week: {'mon': '09:00-09:00'}),
      ];
    await showPage(
      tester,
      server,
      DayStep(
        businessId: 'b1',
        branch: Branch.fromJson(server.branches.first),
        day: 'mon',
      ),
    );
    expect(byKey('day-error'), findsOneWidget);
    await tapKey(tester, 'day-save');
    expect(server.said, isEmpty);
    await tapKey(tester, 'day-whole');
    await tapKey(tester, 'day-save');
    expect(server.last.body['operatingHours'], {'mon': '00:00-24:00'});
  });

  testWidgets('a pin is sent only where somebody put it', (tester) async {
    final server = _Place()..branches = [];
    await showPage(
      tester,
      server,
      WhereSteps.add(
        businessId: 'b1',
        word: 'branch',
        first: true,
        findMe: () async => throw 'off',
        map: _map,
      ),
    );
    await typeIn(tester, 'where-address', 'Osu, by the bank');
    await tapKey(tester, 'where-next');
    expect(find.text('Later'), findsOneWidget);
    await tapKey(tester, 'where-here');
    expect(byKey('where-error'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    await tapKey(tester, 'map');
    await tapKey(tester, 'where-next');
    expect(server.last.body, {
      'label': 'Main branch',
      'address': 'Osu, by the bank',
      'latitude': 5.651235,
      'longitude': -0.1,
      'isPrimary': true,
    });
  });

  // Google's map closes the app when a build has no key for it.
  testWidgets('a build without a map takes the place from the phone', (
    tester,
  ) async {
    final server = _Place()..branches = [];
    await showPage(
      tester,
      server,
      WhereSteps.add(
        businessId: 'b1',
        word: 'branch',
        first: true,
        findMe: () async => const LatLng(5.6, -0.2),
      ),
    );
    await typeIn(tester, 'where-address', 'Osu, by the bank');
    await tapKey(tester, 'where-next');
    expect(find.byType(GoogleMap), findsNothing);
    await tapKey(tester, 'where-here');
    expect(find.text('Your place is where you are standing now.'), findsOne);
    await tapKey(tester, 'where-next');
    expect(server.last.body['latitude'], 5.6);
    expect(server.last.body['longitude'], -0.2);
  });

  testWidgets('added without a pin, no place is made up', (tester) async {
    final server = _Place();
    await showPage(
      tester,
      server,
      const WhereSteps.add(businessId: 'b1', word: 'branch', map: _map),
    );
    expect(find.text('What do you call it?'), findsOneWidget);
    await typeIn(tester, 'where-name', 'Tema');
    await tapKey(tester, 'where-next');
    await typeIn(tester, 'where-address', 'Community 1');
    await tapKey(tester, 'where-next');
    await tapKey(tester, 'where-next');
    expect(server.last.body, {'label': 'Tema', 'address': 'Community 1'});
  });

  testWidgets('tables: the next name is offered, the code is shown', (
    tester,
  ) async {
    final server = _Place()
      ..branches = [
        _branch(
          'l1',
          tables: [
            {'id': 't1', 'label': 'Table 4'},
          ],
        ),
      ];
    await showPage(
      tester,
      server,
      const TablesScreen(businessId: 'b1', branchId: 'l1'),
    );
    await tapKey(tester, 'table-add');
    expect(find.text('Table 5'), findsOneWidget);
    await tapKey(tester, 'fact-save');
    expect(server.last.path, '/business/locations/l1/tables');
    expect(server.last.body, {'label': 'Table 5'});

    await tapKey(tester, 'table-t1');
    expect(byKey('table-code'), findsOneWidget);
    await tapKey(tester, 'table-remove');
    await tester.tap(find.text('Take it away').last);
    await settle(tester);
    expect(server.last.method, 'DELETE');
    expect(server.last.path, '/business/tables/t1');
  });

  testWidgets('somebody who only looks after tables sees no switch', (
    tester,
  ) async {
    final server = _Place(
      rights: const ['restaurant.tables.manage'],
      owner: false,
    );
    await showPage(tester, server, _page);
    expect(byKey('place-open'), findsNothing);
    expect(byKey('place-papers'), findsNothing);
    expect(byKey('branch-add'), findsNothing);
    await tapKey(tester, 'branch-l1');
    expect(byKey('branch-tables'), findsOneWidget);
    expect(byKey('branch-more'), findsNothing);
  });

  testWidgets('a filling station has stations, and no tables', (tester) async {
    await showPage(tester, _Place(kind: 'FUEL'), _page);
    expect(find.text('Add a station'), findsOneWidget);
    expect(byKey('place-codes'), findsNothing);
    await tapKey(tester, 'branch-l1');
    expect(byKey('branch-tables'), findsNothing);
  });

  testWidgets('a refused paper says why and is sent again alone', (
    tester,
  ) async {
    final uploads = _Uploads();
    final server = _Place()
      ..facts = const {'kybStatus': 'REJECTED'}
      ..documents = [
        {
          'documentType': 'DIRECTOR_ID_FRONT',
          'status': 'REJECTED',
          'reviewNotes': 'The name cannot be read.',
        },
        {'documentType': 'TAX_IDENTIFICATION', 'status': 'APPROVED'},
      ];
    await showPage(
      tester,
      server,
      PapersScreen(
        businessId: 'b1',
        photograph: (_, _) async => File('paper.jpg'),
      ),
      more: [businessServiceProvider.overrideWithValue(uploads)],
    );
    expect(find.text('The name cannot be read.'), findsOneWidget);
    await tapKey(tester, 'paper-TAX_IDENTIFICATION');
    expect(byKey('paper-camera'), findsNothing);
    await tapKey(tester, 'paper-DIRECTOR_ID_FRONT');
    await tapKey(tester, 'paper-camera');
    expect(uploads.folder, 'kyb');
    expect(server.last.body, {
      'documents': [
        {
          'documentType': 'DIRECTOR_ID_FRONT',
          'documentUrl': 'https://x.test/paper.jpg',
        },
      ],
    });
  });

  for (final (text, size) in const [
    (2.0, Size(320, 640)),
    (1.0, Size(390, 844)),
  ]) {
    testWidgets('the pages fit at text size $text', (tester) async {
      final server = _Place();
      await showPage(tester, server, _page, text: text, size: size);
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'place-more');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'branch-l1');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'branch-hours');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'hours-mon');
      expect(tester.takeException(), isNull);
    });
  }

  test('hours in words', () {
    expect(hoursWords('08:00-22:00'), '08:00 to 22:00');
    expect(hoursWords('00:00-24:00'), 'All day');
    expect(hoursWords('closed'), 'Closed');
    expect(hoursWords(null), 'Not said');
    expect(hoursWords('late'), 'Not said');
  });

  test('a special day stands before the usual week', () {
    final b = Branch.fromJson(
      _branch(
        'l1',
        special: [
          {'id': 'e1', 'date': '2026-12-28', 'isClosed': true},
        ],
      ),
    );
    expect(b.hoursOn(DateTime(2026, 12, 28)), 'closed');
    expect(b.hoursOn(DateTime(2027, 1, 4)), '08:00-22:00');
  });
}
