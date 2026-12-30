import 'dart:async';
import 'dart:convert';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

String _stamp(int version) =>
    DateTime.utc(2026, 12, 30, 14, 0, version).toIso8601String();

Map<String, dynamic> _ticket({
  int version = 1,
  String status = 'PREPARING',
  String rice = 'NEW',
  String soup = 'PREPARING',
}) => {
  'id': 'ticket',
  'businessProfileId': 'eat',
  'employeeId': 'cook',
  'locationId': 'north',
  'status': status,
  'updatedAt': _stamp(version),
  'needsInstructionReview': false,
  'items': [
    {'id': 'rice', 'name': 'Rice', 'quantity': 1, 'status': rice},
    {'id': 'soup', 'name': 'Soup', 'quantity': 1, 'status': soup},
  ],
};

class _Api extends ApiClient {
  var row = _ticket();
  final writes = <Map<String, dynamic>>[];
  final paths = <String>[];
  final businesses = <String?>[];
  final answers = <Map<String, dynamic>>[];
  Completer<void>? blocked;
  var reads = 0;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    reads++;
    return http.Response(
      jsonEncode({
        'success': true,
        'board': {
          'counts': {'READY': 0},
          'allOrders': [row],
        },
      }),
      200,
    );
  }

  @override
  Future<http.Response> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    writes.add(body!);
    paths.add(endpoint);
    businesses.add(headers?['x-azaman-business']);
    final answer = answers.removeAt(0);
    await blocked?.future;
    return http.Response(jsonEncode({'success': true, 'order': answer}), 200);
  }
}

Future<KitchenBoard> _board(_Api api) async {
  final board = KitchenBoard(
    KitchenService(api, workplaceId: 'eat', branch: 'north'),
  );
  addTearDown(board.dispose);
  await Future<void>.delayed(Duration.zero);
  return board;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'start, ready and served carry the review, including explicit nulls',
    () async {
      final api = _Api();
      final service = KitchenService(api);
      const stages = ['NEW', 'PREPARING', 'READY', 'SERVED'];
      for (var i = 0; i < 3; i++) {
        final row = {
          ..._ticket(status: stages[i], version: i + 1),
          'employeeId': null,
          'locationId': null,
        };
        final ticket = KitchenTicket.fromJson(row);
        api.answers.add(
          {...row, 'status': stages[i + 1], 'updatedAt': _stamp(i + 2)}
            ..remove('items'),
        );
        if (i == 2) {
          await service.serve(ticket);
        } else {
          await service.setStatus(ticket, stages[i + 1]);
        }
        expect(api.writes.last, {
          'expectedEmployeeId': null,
          'locationId': null,
          'expectedUpdatedAt': _stamp(i + 1),
          'expectedStatus': stages[i],
          'status': stages[i + 1],
        });
      }
      expect(api.businesses, ['eat', 'eat', 'eat']);
      expect(api.paths, everyElement(endsWith('/ticket/status')));
    },
  );

  test(
    'each dish step uses the server revision from the preceding reply',
    () async {
      final api = _Api();
      api.answers.addAll([
        _ticket(version: 2, rice: 'PREPARING'),
        _ticket(version: 3, rice: 'READY'),
        _ticket(version: 4, rice: 'READY', soup: 'READY', status: 'READY'),
      ]);
      final board = await _board(api);
      final ticket = board.state.tickets.requireValue.single;
      await board.ready(ticket, place: 'HOT');
      expect(api.writes, [
        for (var i = 0; i < 3; i++)
          {
            'itemId': i == 2 ? 'soup' : 'rice',
            'status': i == 0 ? 'PREPARING' : 'READY',
            'expectedUpdatedAt': _stamp(i + 1),
            'expectedEmployeeId': 'cook',
            'locationId': 'north',
            'expectedStatus': 'PREPARING',
          },
      ]);
      expect(api.paths, everyElement(endsWith('/ticket/item-status')));
      expect(api.businesses, ['eat', 'eat', 'eat']);
      expect(board.state.problems, isEmpty);
      expect(api.reads, 2);
      // The board still reports the old ticket. A reply alone never moves it.
      expect(board.state.tickets.requireValue.single.status, 'PREPARING');
    },
  );

  for (final change in <String, dynamic>{
    'employeeId': 'another',
    'businessProfileId': 'another',
    'locationId': 'south',
    'id': 'another',
    'status': 'SERVED',
    'needsInstructionReview': true,
    'updatedAt': _stamp(0),
    'items': [],
  }.entries) {
    test('a changed ${change.key} in a reply stops the next write', () async {
      final api = _Api();
      api.answers.add({
        ..._ticket(version: 2, rice: 'PREPARING'),
        change.key: change.value,
      });
      final board = await _board(api);
      final ticket = board.state.tickets.requireValue.single;
      await board.itemReady(ticket, ticket.items.first);
      expect(api.writes, hasLength(1));
      expect(board.state.problems, contains('ticket'));
      expect(api.reads, 2);
    });
  }

  for (final reason in ['reassignment', 'access loss']) {
    test('a valid reply cannot resume a dish after $reason', () async {
      final api = _Api();
      api.answers.add(_ticket(version: 2, rice: 'PREPARING'));
      api.blocked = Completer<void>();
      final board = await _board(api);
      final ticket = board.state.tickets.requireValue.single;
      var allowed = true;
      final action = board.itemReady(
        ticket,
        ticket.items.first,
        stillAllowed: () => allowed,
      );
      expect(api.writes, hasLength(1));
      if (reason == 'reassignment') {
        api.row['employeeId'] = 'other';
        await board.refresh();
      } else {
        allowed = false;
      }
      api.blocked!.complete();
      await action;
      if (reason == 'reassignment') {
        await board.itemReady(ticket, ticket.items.first);
      }
      expect(api.writes, hasLength(1));
    });
  }

  test(
    'an older reply cannot supply an unknown cook for a second write',
    () async {
      final api = _Api();
      api.row.remove('employeeId');
      api.answers.add(
        _ticket(version: 2, rice: 'PREPARING')..remove('employeeId'),
      );
      final board = await _board(api);
      final ticket = board.state.tickets.requireValue.single;
      await board.itemReady(ticket, ticket.items.first);
      expect(api.writes.single.containsKey('expectedEmployeeId'), isFalse);
      expect(api.reads, 2);
    },
  );

  test(
    'malformed or foreign board fields cannot silently lose scope',
    () async {
      final api = _Api();
      final service = KitchenService(api, workplaceId: 'eat', branch: 'north');
      for (final invalid in [
        {'businessProfileId': 'other'},
        {'locationId': 'south'},
        {'employeeId': ''},
        {'updatedAt': 'yesterday'},
        {'status': 'unknown'},
      ]) {
        final ticket = KitchenTicket.fromJson({..._ticket(), ...invalid});
        await expectLater(
          service.setStatus(ticket, 'READY'),
          throwsFormatException,
        );
      }
      expect(api.writes, isEmpty);
    },
  );
}
