// =============================================================================
// AZAMAN — THE DEMO SERVER
//
// Demo mode has no backend. This is the stand-in that answers the app's API
// calls, in one place and in the same shapes the real server uses.
//
//   1. It waits like a network would (a few hundred milliseconds, seconds when
//      "Slow" is chosen in Developer options).
//   2. It can fail like a network would: offline, a server error on every third
//      change ("Flaky"), or once on demand ("Fail the next change").
//   3. Handlers that keep session state (the launch edition, early-access
//      lists, and what later slices add) answer first. A handler that does not
//      know a call returns null.
//   4. Everything else falls through to the fixed seed answers in
//      [DemoInterceptor], exactly as before.
//
// It is only reached from the API client when [AppConfig.demoMode] is on. It
// never opens a socket and never touches storage.
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'package:azaman/data/demo_interceptor.dart';
import 'package:azaman/demo/demo_pricing.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/demo_handlers.dart';
import 'package:azaman/services/api_client.dart';

/// What a handler is asked.
class DemoCall {
  const DemoCall({
    required this.method,
    required this.endpoint,
    this.body = const <String, dynamic>{},
  });

  final String method;

  /// The path and query exactly as the app sent it (no host, no `/api`).
  final String endpoint;
  final Map<String, dynamic> body;

  String get path => endpoint.split('?').first;

  Map<String, String> get query => Uri.parse(endpoint).queryParameters;

  bool get isRead => method == 'GET';
}

/// What a handler answers with.
class DemoReply {
  const DemoReply(this.status, this.body);

  /// 200 with [body].
  const DemoReply.ok(this.body) : status = 200;

  /// 201 with [body].
  const DemoReply.created(this.body) : status = 201;

  /// An error the way the real server words one: a status, a message and a
  /// stable code the screens can branch on.
  DemoReply.error(this.status, String message, {String? code, Map? extra})
    : body = <String, dynamic>{
        'success': false,
        'message': message,
        if (code != null) 'code': code,
        ...?extra?.cast<String, dynamic>(),
      };

  final int status;
  final Object body;
}

typedef DemoHandler = FutureOr<DemoReply?> Function(DemoCall call);

class DemoServer {
  DemoServer._();

  static final Random _random = Random();

  /// Paths that never wait or fail, so a failure drill cannot lock the app out
  /// of its own start-up check.
  static const Set<String> _alwaysUp = {'/health', '/app-version'};

  static Future<http.Response?> get(String endpoint) =>
      _serve(DemoCall(method: 'GET', endpoint: endpoint));

  static Future<http.Response?> post(
    String endpoint,
    Map<String, dynamic> body,
  ) => _serve(DemoCall(method: 'POST', endpoint: endpoint, body: body));

  static Future<http.Response?> put(
    String endpoint,
    Map<String, dynamic> body,
  ) => _serve(DemoCall(method: 'PUT', endpoint: endpoint, body: body));

  static Future<http.Response?> patch(
    String endpoint, [
    Map<String, dynamic>? body,
  ]) => _serve(
    DemoCall(method: 'PATCH', endpoint: endpoint, body: body ?? const {}),
  );

  static Future<http.Response?> delete(String endpoint) =>
      _serve(DemoCall(method: 'DELETE', endpoint: endpoint));

  /// The network conditions for something that does not go through [get] or
  /// [post], such as the bills gateway: wait like a network, then refuse the
  /// way a failing network does (offline, flaky, "fail the next change").
  /// Call it before a change takes effect, so a refusal changes nothing.
  static Future<void> gate(
    String label, {
    required bool change,
    String method = 'POST',
  }) async {
    final call = DemoCall(method: change ? method : 'GET', endpoint: label);
    await _conditions(call, DateTime.now());
  }

  static Future<void> _conditions(DemoCall call, DateTime started) async {
    final state = DemoState.instance;
    await _wait(state);
    if (state.network == DemoNetwork.offline) {
      _note(call, 0, started);
      throw http.ClientException('Demo network is off: no connection.');
    }
    if (!call.isRead && state.shouldFailChange()) {
      _note(call, 503, started);
      throw ApiException(
        message: 'Something went wrong on our side. Please try again.',
        statusCode: 503,
        code: 'DEMO_UNAVAILABLE',
      );
    }
  }

  static Future<http.Response?> _serve(DemoCall call) async {
    final started = DateTime.now();
    final alwaysUp = _alwaysUp.contains(call.path);

    if (!alwaysUp) await _conditions(call, started);

    final http.Response? response = await _answer(call);
    final status = response?.statusCode ?? 0;
    _note(call, status, started);
    if (response != null && status >= 400) {
      // Hand a refusal over as the exception the real client would raise, so a
      // screen's failure path runs exactly as it would against the server.
      Map<String, dynamic>? parsed;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) parsed = decoded;
      } catch (_) {
        parsed = null;
      }
      throw ApiException(
        message: parsed?['message']?.toString() ?? 'Request failed',
        statusCode: status,
        code: parsed?['code']?.toString(),
        body: parsed,
      );
    }
    return response;
  }

  static Future<http.Response?> _answer(DemoCall call) async {
    for (final handler in demoHandlers) {
      final reply = await handler(call);
      if (reply != null) return _json(reply);
    }
    switch (call.method) {
      case 'GET':
        return _withCedi(DemoInterceptor.tryGet(call.endpoint));
      case 'POST':
        return DemoInterceptor.tryPost(call.endpoint, call.body);
      case 'PUT':
        return DemoInterceptor.tryPut(call.endpoint, call.body);
      case 'PATCH':
        return DemoInterceptor.tryPatch(call.endpoint);
      case 'DELETE':
        return DemoInterceptor.tryDelete(call.endpoint);
    }
    return null;
  }

  /// Gives seeded dollar prices a cedi price (see demo_pricing.dart).
  static http.Response? _withCedi(http.Response? res) {
    if (res == null || !res.body.contains('priceUsdc')) return res;
    try {
      final tree = addDemoCediPrices(jsonDecode(res.body));
      return http.Response(
        jsonEncode(tree),
        res.statusCode,
        headers: res.headers,
      );
    } catch (_) {
      return res;
    }
  }

  static http.Response _json(DemoReply reply) => http.Response(
    jsonEncode(reply.body),
    reply.status,
    headers: {'content-type': 'application/json'},
  );

  static Future<void> _wait(DemoState state) async {
    if (!state.liveSession) return;
    final (low, high) = switch (state.network) {
      DemoNetwork.normal => (180, 450),
      DemoNetwork.slow => (2200, 4000),
      DemoNetwork.flaky => (200, 600),
      DemoNetwork.offline => (120, 220),
    };
    await Future<void>.delayed(
      Duration(milliseconds: low + _random.nextInt(high - low)),
    );
  }

  static void _note(DemoCall call, int status, DateTime started) {
    if (!DemoState.instance.liveSession) return;
    DemoState.instance.record(
      DemoRequestLog(
        method: call.method,
        path: call.path,
        status: status,
        millis: DateTime.now().difference(started).inMilliseconds,
        at: started,
      ),
    );
  }
}
