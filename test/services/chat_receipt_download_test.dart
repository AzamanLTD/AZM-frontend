import 'dart:async';
import 'dart:io';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:azaman/services/chat_receipt_download.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Auth extends AuthProvider {
  @override
  User? user;
  @override
  bool get isAuthenticated => user != null;
  void switchTo(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': 'person$id',
            'token': 'test',
            'role': 'USER',
          });
    notifyListeners();
  }
}

class _Api extends ApiClient {
  final calls = <String>[];
  final answer = Completer<http.Response>();
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    expect(requireAuth, isTrue);
    expect(headers?['Accept'], 'application/pdf');
    calls.add(endpoint);
    return answer.future;
  }
}

ReceiptItem _row({
  String id = 'tr-12',
  String? url,
  String status = 'COMPLETED',
}) => ReceiptItem(
  id: id,
  friendshipId: 'f1',
  amount: 5,
  currency: 'GHS',
  type: 'SEND',
  status: status,
  direction: 'SENT',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  downloadUrl: url ?? '/api/receipts/transfer/$id',
);

const _pdf = '%PDF-1.7\nreceipt\n%%EOF\n';
http.Response _reply({
  String data = _pdf,
  String type = 'application/pdf',
  int code = 200,
}) => http.Response(data, code, headers: {'content-type': type});

void main() {
  late Directory root;
  late _Api api;
  late ChatReceiptDownloads session;
  late List<String> opened;
  bool visible() => true;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('chat-receipt-test-');
    opened = [];
    api = _Api();
    session = ChatReceiptDownloads(
      userId: 'a',
      api: api,
      temporaryDirectory: () async => root,
      viewer: (path) async {
        opened.add(path);
        return true;
      },
    );
  });
  tearDown(() async {
    await session.close();
    await root.delete(recursive: true);
  });
  test(
    'canonical API prefix appears once and the viewer never receives the transfer ID',
    () async {
      api.answer.complete(_reply(type: 'application/pdf; charset=binary'));
      await session.open(_row(), visible: visible);
      await session.open(
        _row(url: '/receipts/transfer/tr-12'),
        visible: visible,
      );
      expect(api.calls, [
        '/receipts/transfer/tr-12',
        '/receipts/transfer/tr-12',
      ]);
      expect(opened.toSet(), hasLength(2));
      for (final path in opened) {
        expect(File(path).uri.pathSegments.last, 'document.pdf');
        expect(path, isNot(contains('tr-12')));
        expect(await File(path).readAsString(), _pdf);
      }
      await session.close();
      expect(await root.list().toList(), isEmpty);
    },
  );
  test(
    'wrong routes, unsafe IDs, and pending transfers never reach the client',
    () async {
      for (final row in [
        _row(id: '../test'),
        _row(id: ''),
        _row(id: 'x%2Fy'),
        _row(url: 'https://example.org/file'),
        _row(url: '/api/receipts/transfer/other'),
        _row(status: 'PENDING'),
      ]) {
        await expectLater(
          session.open(row, visible: visible),
          throwsFormatException,
        );
      }
      expect(api.calls, isEmpty);
    },
  );
  test(
    'signing out and back in invalidates the old download even with the same user',
    () async {
      final auth = _Auth();
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => auth),
          apiClientProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);
      final anonymous = container.read(chatReceiptDownloadsProvider);
      await anonymous.open(_row(), visible: visible);
      expect(api.calls, isEmpty);
      auth.switchTo('a');
      final old = container.read(chatReceiptDownloadsProvider);
      final waiting = old.open(_row(), visible: visible);
      expect(api.calls, hasLength(1));
      auth.switchTo(null);
      auth.switchTo('a');
      expect(old.active, isFalse);
      api.answer.complete(_reply());
      await waiting;
      expect(container.read(chatReceiptDownloadsProvider).active, isTrue);
    },
  );
  test('late responses do not open after the screen closes', () async {
    var current = true;
    final done = session.open(_row(), visible: () => current);
    current = false;
    api.answer.complete(_reply());
    await done;
    expect(opened, isEmpty);
    expect(await root.list().toList(), isEmpty);
  });
  test('discard failures, mislabeled data, and incomplete PDFs', () async {
    for (final response in [
      _reply(code: 403),
      _reply(type: 'text/html'),
      _reply(data: '<html>failure</html>'),
      _reply(data: '%PDF-1.7\nincomplete'),
    ]) {
      final client = _Api()..answer.complete(response);
      final download = ChatReceiptDownloads(
        userId: 'a',
        api: client,
        temporaryDirectory: () async => root,
        viewer: (_) async => fail('invalid file opened'),
      );
      await expectLater(
        download.open(_row(), visible: visible),
        throwsFormatException,
      );
      await download.close();
    }
    expect(await root.list().toList(), isEmpty);
  });
  test('viewer failure leaves no file', () async {
    final download = ChatReceiptDownloads(
      userId: 'a',
      api: api,
      temporaryDirectory: () async => root,
      viewer: (_) async => false,
    );
    api.answer.complete(_reply());
    await expectLater(
      download.open(_row(), visible: visible),
      throwsStateError,
    );
    await download.close();
    expect(await root.list().toList(), isEmpty);
  });
  test(
    'closing a session while a viewer is launching removes the temporary file',
    () async {
      final launch = Completer<bool>();
      final started = Completer<void>();
      final download = ChatReceiptDownloads(
        userId: 'a',
        api: api,
        temporaryDirectory: () async => root,
        viewer: (_) {
          started.complete();
          return launch.future;
        },
      );
      api.answer.complete(_reply());
      final waiting = download.open(_row(), visible: visible);
      await started.future;
      await download.close();
      expect(await root.list().toList(), isEmpty);
      launch.complete(true);
      await waiting;
    },
  );
}
