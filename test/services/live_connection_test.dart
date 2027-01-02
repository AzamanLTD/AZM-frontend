// THE LIVE CONNECTION HAS TO OPEN ON A PHONE.
//
// Chat, order steps and balances arrive over it. The socket library accepts
// "polling" on a phone but has no polling there: it opens a web socket and
// tells the server it is polling, and a real server answers that as polling, so
// the connection times out again and again and nothing ever arrives. The server
// below keeps the same rule as the real one.

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'package:azaman/services/socket_service.dart';

/// The opening of a Socket.IO server, no more: a web socket is accepted only
/// when the request says it is one.
Future<HttpServer> _server(List<String?> asked) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final transport = request.uri.queryParameters['transport'];
    asked.add(transport);
    const open =
        '0{"sid":"engine","upgrades":[],"pingInterval":25000,'
        '"pingTimeout":20000,"maxPayload":1000000}';
    if (transport != 'websocket' ||
        !WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.write(open);
      await request.response.close();
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    socket.add(open);
    socket.listen((message) {
      if (message is String && message.startsWith('40')) {
        socket.add('40{"sid":"namespace"}');
      }
    });
  });
  return server;
}

void main() {
  testWidgets(
    'foreground renewals stop on background and never stack on reconnect',
    (tester) async {
      final lease = ForegroundLease();
      addTearDown(lease.stop);
      final events = <(String, bool)>[];
      void send(String event, bool value) => events.add((event, value));
      lease.report(true, send);
      expect(events, [('app_on_screen', true), ('app_screen_lease', true)]);
      await tester.pump(const Duration(seconds: 24));
      expect(events, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
      expect(events.last, ('app_screen_lease', true));
      expect(events, hasLength(3));
      lease.report(true, send);
      events.clear();
      await tester.pump(const Duration(seconds: 50));
      expect(events, [('app_screen_lease', true), ('app_screen_lease', true)]);
      lease.report(false, send);
      await tester.pump(const Duration(seconds: 100));
      expect(events, hasLength(3));
      expect(events.last, ('app_on_screen', false));
      lease.report(true, send);
      lease.stop();
      events.clear();
      await tester.pump(const Duration(seconds: 100));
      expect(events, isEmpty);
    },
  );
  test('the connection opens the way a phone opens it', () async {
    final asked = <String?>[];
    final server = await _server(asked);
    final socket = io.io(
      'http://127.0.0.1:${server.port}',
      liveConnectionOptions('a-token'),
    );
    addTearDown(() async {
      socket.dispose();
      await server.close(force: true);
    });

    final connected = Completer<void>();
    socket.onConnect((_) {
      if (!connected.isCompleted) connected.complete();
    });
    if (socket.connected && !connected.isCompleted) connected.complete();

    await connected.future.timeout(const Duration(seconds: 8));
    expect(asked, ['websocket'], reason: 'one request, and it is a web socket');
  });

  test('the server learns when the app is put away, and not from a glance', () {
    expect(SocketService.onScreenIn(AppLifecycleState.resumed), isTrue);
    for (final away in [
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]) {
      expect(SocketService.onScreenIn(away), isFalse);
    }
    // The phone's own shade drawn over the app.
    expect(SocketService.onScreenIn(AppLifecycleState.inactive), isNull);
  });

  test('a phone never asks for polling, a browser may fall back to it', () {
    expect(liveTransports(web: false), ['websocket']);
    expect(liveTransports(web: true), ['websocket', 'polling']);
  });
}
