import 'dart:async';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/ticket_provider.dart';
import 'package:azaman/services/ticket_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Account extends AuthProvider {
  @override
  User? user;

  void change(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': id,
            'token': 'test',
            'role': 'USER',
          });
    notifyListeners();
  }
}

Ticket _ticket(
  String id, {
  String chat = 'friends',
  TicketStatus status = TicketStatus.open,
}) => Ticket.fromJson({
  'id': id,
  'friendshipId': chat,
  'creatorId': 1,
  'counterpartyId': 2,
  'createdAt': '2026-12-02T12:00:00Z',
  'status': status.wire,
  'targetCurrency': 'GHS',
  'targetAmount': 10,
});

class _Service extends Fake implements TicketService {
  final pending = <Completer<TicketListResponse>>[];
  final creation = Completer<Ticket>();

  @override
  Future<TicketListResponse> listTickets({
    required String friendshipId,
    TicketStatus? status,
    String? cursor,
    int limit = 50,
  }) {
    final result = Completer<TicketListResponse>();
    pending.add(result);
    return result.future;
  }

  @override
  Future<Ticket> createTicket({
    required String friendshipId,
    required String name,
    required TicketType type,
    required double targetAmount,
    required String targetCurrency,
    String? memo,
  }) => creation.future;

  void finish(int offset, List<Ticket> tickets) {
    for (final status in TicketStatus.values) {
      final call = pending[offset + status.index];
      if (!call.isCompleted) {
        call.complete(
          TicketListResponse(
            tickets: tickets.where((t) => t.status == status).toList(),
            hasMore: false,
          ),
        );
      }
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dashboard = ticketDashboardProvider('friends');
  late _Account auth;
  late _Service service;
  late ProviderContainer scope;
  late TicketDashboardNotifier notifier;
  setUp(() {
    auth = _Account()..change('1');
    service = _Service();
    scope = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => auth),
        dashboardTicketServiceProvider.overrideWithValue(service),
      ],
    );
    scope.listen(dashboard, (_, __) {});
    notifier = scope.read(dashboard.notifier);
  });
  tearDown(() => scope.dispose());

  test(
    'the same chat key has no inherited data after a member switch or sign out',
    () async {
      notifier.onRealtimeTicketCreated(_ticket('cached'));
      final old = notifier.refresh();
      auth.change('2');
      expect(scope.read(dashboard).openTickets, isEmpty);
      notifier.onRealtimeTicketCreated(_ticket('late'));
      service.finish(0, [_ticket('private')]);
      await old;
      expect(scope.read(dashboard).openTickets, isEmpty);
      auth.change(null);
      final signedOut = scope.read(dashboard.notifier);
      await signedOut.refresh();
      signedOut.onRealtimeTicketCreated(_ticket('stale'));
      expect(service.pending, hasLength(3));
      expect(scope.read(dashboard).openTickets, isEmpty);
    },
  );

  test('a late create result is never returned to a new member', () async {
    final creation = notifier.createTicket(
      name: 'Order',
      type: TicketType.buy,
      targetAmount: 10,
      targetCurrency: 'GHS',
    );
    auth.change('2');
    service.creation.complete(_ticket('old'));
    await expectLater(creation, throwsStateError);
    expect(scope.read(dashboard).openTickets, isEmpty);
  });

  test('old success and denial cannot overwrite a newer read', () async {
    final first = notifier.refresh();
    final second = notifier.refresh();
    final newest = notifier.refresh();
    service.finish(6, [_ticket('current'), _ticket('other', chat: 'wrong')]);
    await newest;
    service.finish(0, [_ticket('stale')]);
    service.pending[3].completeError(
      const TicketServiceException(statusCode: 403, message: 'old'),
    );
    service.finish(3, []);
    await Future.wait([first, second]);
    expect(scope.read(dashboard).openTickets.single.id, 'current');
    expect(scope.read(dashboard).error, isNull);
  });

  test(
    'realtime updates survive refresh and a duplicate create cannot reopen a closed ticket',
    () async {
      final pending = notifier.refresh();
      notifier.onRealtimeTicketCreated(_ticket('new'));
      notifier.onRealtimeTicketStatusChanged(
        _ticket('moved', status: TicketStatus.closed),
      );
      notifier.onRealtimeTicketCreated(_ticket('moved'));
      service.finish(0, [_ticket('moved'), _ticket('new'), _ticket('old')]);
      await pending;
      expect(scope.read(dashboard).openTickets.map((t) => t.id), [
        'new',
        'old',
      ]);
      expect(scope.read(dashboard).closedTickets.single.id, 'moved');
    },
  );

  test('denial clears all buckets before a slow sibling returns', () async {
    for (final status in TicketStatus.values) {
      notifier.onRealtimeTicketStatusChanged(
        _ticket(status.name, status: status),
      );
    }
    final pending = notifier.refresh();
    service.pending[0].completeError(StateError('offline'));
    service.pending[1].completeError(
      const TicketServiceException(statusCode: 403, message: 'denied'),
    );
    await Future<void>.delayed(Duration.zero);
    for (final status in TicketStatus.values) {
      expect(scope.read(dashboard).ticketsFor(status), isEmpty);
    }
    expect(scope.read(dashboard).isLoading, isFalse);
    service.finish(0, [_ticket('late', status: TicketStatus.cancelled)]);
    await pending;
    expect(scope.read(dashboard).cancelledTickets, isEmpty);
  });

  test('disposed dashboards ignore late failures and socket events', () async {
    final pending = notifier.refresh();
    scope.invalidate(dashboard);
    scope.read(dashboard);
    service.pending.first.completeError(StateError('offline'));
    service.finish(0, []);
    await pending;
    notifier.onRealtimeTicketCreated(_ticket('late'));
    expect(scope.read(dashboard).error, isNull);
    expect(scope.read(dashboard).openTickets, isEmpty);
  });
}
