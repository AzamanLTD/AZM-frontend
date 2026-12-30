import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/utils/durable_operation_registry.dart';

/// A centralized API client for handling HTTP requests to the Azaman backend.
/// Provides consistent error handling, authentication headers, timeouts,
/// and base URL management.
class ApiClient {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final http.Client _client;

  /// [client] is injectable so tests can pass a MockClient and assert the
  /// exact wire headers financial mutations produce. Every other client sends
  /// over [wire].
  ApiClient({http.Client? client, DateTime Function()? now})
    : _client = client ?? wire,
      _now = now ?? DateTime.now;
  final DateTime Function() _now;

  // These list and badge reads are shared by several tabs. Remember only
  // the retry deadline, never a user's token, query or response. Writes,
  // verification, money, individual threads and public reads are independent.
  static const _inboxReads = {
    '/friends',
    '/friends/requests',
    '/friends/chat/unread-count',
    '/group-chats',
    '/business-os/employees/team/unread',
  };
  static Expando<DateTime> _resumeInbox = Expando();

  void _checkInboxDeadline() {
    final deadline = _resumeInbox[_client];
    if (deadline == null) return;
    if (_now().isBefore(deadline)) {
      throw ApiException(
        statusCode: 429,
        message: 'Too many requests. Please wait a moment and try again.',
      );
    }
    _resumeInbox[_client] = null;
  }

  void _pauseInbox(http.Response response) {
    // The API uses delta seconds. Bound invalid values so a clock issue
    // or malformed response cannot keep a tab quiet indefinitely.
    final seconds =
        int.tryParse(response.headers['retry-after'] ?? '') ??
        int.tryParse(response.headers['ratelimit-reset'] ?? '') ??
        15;
    final until = _now().add(Duration(seconds: seconds.clamp(1, 120)));
    final previous = _resumeInbox[_client];
    if (previous == null || until.isAfter(previous)) {
      _resumeInbox[_client] = until;
    }
  }

  /// The one connection to the server. A second one would have to shake hands
  /// with it again, which on a poor line is felt as a page that hangs.
  static final http.Client wire = _PhoneClient();

  // All clients share secure storage. Never replay an expired request or
  // apply a refresh response once a different session owns that storage.
  static int _session = 0;
  static void sessionChanged() {
    _session++;
    _resumeInbox = Expando();
  }

  /// One refresh at a time for everybody on the same connection: the first
  /// ends the old refresh token, so a second one would be refused.
  static final _refreshes = Expando<_RefreshRun>();

  /// The refusals a new access token can answer. The server sends
  /// TOKEN_STALE when the account's rights changed since the token was made
  /// and expects the client to refresh, exactly as for an expired token.
  static const _refreshable = {'TOKEN_EXPIRED', 'TOKEN_STALE'};

  static String get baseUrl => AppConfig.apiUrl;

  Future<http.Response> _executeWithRefresh(
    Future<http.Response> Function() makeRequest,
  ) async {
    final session = _session;
    try {
      return await makeRequest();
    } on ApiException catch (e) {
      if (session == _session &&
          e.statusCode == 401 &&
          _refreshable.contains(e.code)) {
        final refresh = await _tryRefreshToken();
        if (session == _session) {
          if (refresh == _Refresh.renewed) return await makeRequest();
          if (refresh == _Refresh.unreachable) {
            throw SessionUnconfirmedException(e);
          }
        }
      }
      rethrow;
    }
  }

  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (AppConfig.demoMode) {
      final m = await DemoServer.get(endpoint);
      if (m != null) return m;
    }
    final inbox =
        requireAuth && _inboxReads.contains(endpoint.split('?').first);
    final session = _session;
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      'ngrok-skip-browser-warning': 'true',
      ...?headers,
    };
    return _executeWithRefresh(() async {
      if (inbox) _checkInboxDeadline();
      if (requireAuth) {
        final token = await _storage.read(key: 'auth_token');
        if (token != null) requestHeaders['Authorization'] = 'Bearer $token';
      }
      final response = await _client
          .get(Uri.parse('$baseUrl$endpoint'), headers: Map.of(requestHeaders))
          .timeout(AppConfig.requestTimeout);
      if (inbox && session == _session && response.statusCode == 429) {
        _pauseInbox(response);
      }
      return _handleResponse(response);
    });
  }

  /// POST with the HTTP `Idempotency-Key` header — the single wire contract
  /// for every backend route protected by the r42 shared financial
  /// idempotency authority. Prefer [postFinancial] for money-moving calls.
  ///
  /// The key identifies the OPERATION INSTANCE, not one HTTP attempt:
  /// token-refresh retries inside [_executeWithRefresh] reuse the same
  /// captured header. Financial callers should use [postFinancial], which
  /// draws the key from the durable operation registry and owns the
  /// instance lifecycle; raw keys are for pre-armed gateway paths only.
  ///
  /// Second factor: a refusal for a password, an authenticator code or an
  /// action-bound grant is answered by [SecondFactorGate] (one prompt, then
  /// the SAME request again with the SAME key). See second_factor_gate.dart.
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    if (AppConfig.demoMode) {
      final m = await DemoServer.post(endpoint, body);
      if (m != null) return m;
    }
    if (idempotencyKey != null && idempotencyKey.trim().isEmpty) {
      throw ArgumentError(
        'idempotencyKey must be a non-empty string when provided',
      );
    }
    return SecondFactorGate.send(
      endpoint: endpoint,
      body: body,
      attempt: (b, extraHeaders) => _postOnce(
        endpoint,
        b,
        headers: {...?headers, ...extraHeaders},
        requireAuth: requireAuth,
        idempotencyKey: idempotencyKey,
      ),
      requestGrant: (grantBody) => _postOnce(
        SecondFactorCodes.grantPath,
        grantBody,
        requireAuth: requireAuth,
      ),
    );
  }

  /// A background POST the member did not ask for: one attempt, response
  /// ignored. Unlike [post] it never refreshes the session, never opens the
  /// second-factor prompt, and sends nothing in demo mode or without a token.
  ///
  /// [stillWanted] is asked after the token is read, immediately before the
  /// request leaves.
  Future<void> postOnce(
    String endpoint,
    Map<String, dynamic> body, {
    required bool Function() stillWanted,
  }) async {
    if (AppConfig.demoMode) return;
    final token = await _storage.read(key: 'auth_token');
    if (token == null || token.isEmpty || !stillWanted()) return;
    await _client
        .post(
          Uri.parse('$baseUrl$endpoint'),
          headers: {
            'Content-Type': 'application/json',
            'ngrok-skip-browser-warning': 'true',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        )
        .timeout(AppConfig.requestTimeout);
  }

  /// A read expressed as a POST. Recheck its scope after each token read,
  /// including a retry after refresh. No query can cross an account change.
  Future<http.Response> postWhileCurrent(
    String endpoint,
    Map<String, dynamic> body, {
    required bool Function() stillWanted,
  }) {
    final session = _session;
    if (AppConfig.demoMode) return post(endpoint, body);
    return _postOnce(
      endpoint,
      body,
      stillWanted: () => session == _session && stillWanted(),
    );
  }

  /// One POST on the wire: no second-factor handling.
  Future<http.Response> _postOnce(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
    bool Function()? stillWanted,
  }) async {
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      'ngrok-skip-browser-warning': 'true',
      ...?headers,
    };
    if (idempotencyKey != null) {
      if (idempotencyKey.trim().isEmpty) {
        throw ArgumentError(
          'idempotencyKey must be a non-empty string when provided',
        );
      }
      requestHeaders['Idempotency-Key'] = idempotencyKey.trim();
    }
    return _executeWithRefresh(() async {
      if (requireAuth) {
        final token = await _storage.read(key: 'auth_token');
        if (stillWanted != null && (token == null || token.isEmpty)) {
          throw StateError('The session is no longer current.');
        }
        if (token != null) requestHeaders['Authorization'] = 'Bearer $token';
      }
      if (stillWanted != null && !stillWanted()) {
        throw StateError('The request is no longer current.');
      }
      final response = await _client
          .post(
            Uri.parse('$baseUrl$endpoint'),
            headers: Map.of(requestHeaders),
            body: jsonEncode(body),
          )
          .timeout(AppConfig.requestTimeout);
      return _handleResponse(response);
    });
  }

  /// The account namespace for durable operations: the signed-in user's
  /// id from secure storage, or 'anon' when unavailable (demo mode, tests,
  /// pre-auth). Records are namespaced per account so one user's pending
  /// operation can never become another's.
  ///
  /// [failClosed] (close-out review 2, finding 4): when true, an
  /// unavailable/empty stored identity does NOT fall back to 'anon' — it
  /// throws [FinancialAccountUnavailableException]. Authenticated financial
  /// paths use this: silently pivoting from the user's namespace to 'anon'
  /// would make their pending operations invisible and mint fresh keys for
  /// what the user believes is a retry — the exact lost-identity bug r42
  /// exists to prevent. 'anon' remains only for explicitly unauthenticated
  /// contexts (tests pass [requireAuth] false; demo mode short-circuits
  /// before this is ever consulted).
  /// Test seam (mirrors the registry's storageWriterOverride): forces
  /// account-namespace resolution to a controlled behavior, e.g. a
  /// secure-storage failure to prove fail-closed semantics.
  static Future<String> Function()? operationAccountOverride;

  Future<String> operationAccount({bool failClosed = false}) async {
    final overridden = operationAccountOverride;
    if (overridden != null) return overridden();
    // The demo signs in without writing a stored identity, so a fail-closed
    // read would refuse every durable order, payment and booking there. The
    // demo has its own fixed account; nothing leaves the device.
    if (AppConfig.demoMode) return 'demo';
    try {
      final userId = await _storage.read(key: 'user_id');
      if (userId != null && userId.trim().isNotEmpty) return userId;
    } catch (_) {
      if (failClosed) {
        throw const FinancialAccountUnavailableException();
      }
      // Secure storage unavailable (tests / not-yet-bound engine): the
      // anonymous namespace is a safe fallback — it is still a STABLE,
      // isolated namespace for the device.
    }
    if (failClosed) {
      throw const FinancialAccountUnavailableException();
    }
    return 'anon';
  }

  /// Financial mutation POST: the backend r42 authority REQUIRES an
  /// Idempotency-Key on these routes and rejects keyless requests before
  /// the handler runs. This helper makes the requirement impossible to
  /// forget — it refuses to send a money-moving request without the key.
  ///
  /// r42 OPERATION-INSTANCE MODEL (independent review, 2026-09-27):
  /// [operationType] names the operation TYPE / recovery namespace
  /// ("withdrawal.fiat", "trade.accept.<id>", ...) — it NEVER identifies an
  /// instance on its own. The instance identity is a durable
  /// [DurableOperation] record created by [DurableOperationRegistry.begin]
  /// and PERSISTED BEFORE the first request leaves the device.
  ///
  /// [ref] is the caller's per-flow retry handle:
  ///   - ref == null            → begin a NEW instance (fresh key).
  ///   - ref.operationId == null → begin a NEW instance (fresh key) and
  ///     write the instance id into ref before sending.
  ///   - ref.operationId != null → RETRY that instance: the SAME key is
  ///     reused when the body matches the recorded fingerprint. If the
  ///     body has materially changed (or the instance already reached a
  ///     terminal state), this call is treated as a GENUINELY NEW action:
  ///     a fresh instance is begun and the old record is left untouched
  ///     and recoverable — never silently replaced.
  ///
  /// Starting operation B must never disturb outstanding operation A, even
  /// for the same type: every instance is an independent durable record.
  ///
  /// Disposition (the helper owns the lifecycle, mirroring the backend):
  ///       2xx                  → retire (authoritative response received;
  ///                              ref cleared)
  ///       definitive 4xx*      → retire (pre-economic; the backend
  ///                              authority released the claim; ref
  ///                              cleared) *every 4xx except 401/409/429
  ///       401/409/429, 5xx     → retain (may be committed/in-flight — a
  ///                              same-key retry is exactly the protection;
  ///                              ref kept armed)
  ///       network error/timeout → retain (instance stays pending; ref
  ///                              kept armed)
  ///
  /// Where the body carries a legacy in-body identity (clientRequestId),
  /// the helper OVERWRITES it with the instance key: one logical operation,
  /// one identity — in the durable record, in the header, and in the body.
  Future<http.Response> postFinancial(
    String endpoint,
    Map<String, dynamic> body, {
    required String operationType,
    FinancialOperationRef? ref,
    bool requireAuth = true,
    Map<String, String>? headers,
    bool failClosedOnPendingFingerprintChange = false,
  }) async {
    if (operationType.trim().isEmpty) {
      throw ArgumentError(
        'Financial mutations require a non-empty operationType',
      );
    }
    // Demo mode short-circuits before economics: no durable entry needed.
    if (AppConfig.demoMode) {
      final m = await DemoServer.post(endpoint, body);
      if (m != null) return m;
    }
    // Fail closed when the account namespace cannot be established for an
    // authenticated financial mutation (close-out review 2, finding 4):
    // never silently pivot to the anon namespace.
    final account = await operationAccount(failClosed: requireAuth);
    final body_ = Map<String, dynamic>.from(body);

    // Resolve the instance: retry the ref's instance when it is still
    // pending and the body matches; otherwise begin a genuinely new one.
    DurableOperation op;
    var begunHere = true;
    final retryId = ref?.operationId;
    if (retryId != null) {
      try {
        op = await DurableOperationRegistry.retry(
          retryId,
          account: account,
          request: body_,
        );
        begunHere = false; // resumed: an earlier attempt may have run
      } on DurableOperationNotFoundException {
        // Already terminal (or never existed / another namespace): there
        // is no outstanding claim — this is a genuinely new action.
        op = await DurableOperationRegistry.begin(
          account: account,
          type: operationType,
          endpoint: endpoint,
          request: body_,
        );
      } on DurableOperationFingerprintMismatchException {
        // Materially different request while the flow's instance is still
        // PENDING. Default (legacy) semantics: a genuinely NEW instance;
        // the old one stays pending, untouched and recoverable.
        //
        // PR #165 review finding 2: money-moving flows may opt in to
        // FAIL-CLOSED instead — never silently begin a new financial
        // operation while a prior one of the same flow is unresolved.
        // Zero wire traffic in that case.
        if (failClosedOnPendingFingerprintChange) {
          throw PendingFinancialOperationException(ref!.operationId!);
        }
        op = await DurableOperationRegistry.begin(
          account: account,
          type: operationType,
          endpoint: endpoint,
          request: body_,
        );
      }
    } else {
      op = await DurableOperationRegistry.begin(
        account: account,
        type: operationType,
        endpoint: endpoint,
        request: body_,
      );
    }

    // The durable record exists now — arm the caller's handle BEFORE the
    // request leaves the device, so a failure here is a RETRY of this
    // instance on the caller's next attempt.
    if (ref != null) ref.operationId = op.operationId;

    // Shared transmit + disposition (identical contract to the exact-only
    // recovery path): one key on the wire, retire on 2xx / definitive
    // pre-economic 4xx, retain on 401/409/429, 5xx and network loss.
    return _transmitResolved(
      op,
      account,
      body: body_,
      ref: ref,
      requireAuth: requireAuth,
      headers: headers,
      begunHere: begunHere,
    );
  }

  /// Retry ONE recovered instance by replaying its STORED request snapshot.
  ///
  /// This is the authoritative post-death resume path for any operation a
  /// user selects from an explicit recovery surface (e.g. the security
  /// settings "unfinished financial operations" list): exact by
  /// construction — the snapshot IS the body whose fingerprint the durable
  /// record holds, and the ref binds the instance id — so
  /// [postFinancial] retries THAT instance with its ORIGINAL key. Nothing
  /// is guessed, nothing is replaced, and a materially different stored
  /// body is impossible (the snapshot is immutable).
  ///
  /// Disposition is postFinancial's: a 2xx or definitive pre-economic 4xx
  /// retires the instance; retain statuses/network loss keep it armed.
  /// Retry ONE recovered instance by replaying its STORED request snapshot
  /// through the EXACT-ONLY recovery path ([postFinancialRecovered]).
  /// [freshSecrets] supplies freshly gathered step-up credentials for
  /// operations whose secrets were scrubbed at persistence time
  /// (op.secretFields) — the durable record deliberately cannot replay
  /// them.
  Future<http.Response> retryRecovered(
    DurableOperation op, {
    Map<String, dynamic>? freshSecrets,
    bool requireAuth = true,
    Map<String, String>? headers,
  }) {
    return postFinancialRecovered(
      op,
      freshSecrets: freshSecrets,
      requireAuth: requireAuth,
      headers: headers,
    );
  }

  /// EXACT-ONLY recovery send (close-out review 2, finding 1).
  ///
  /// Resumes THIS durable instance — SAME key — or FAILS CLOSED. This path
  /// has NONE of postFinancial's "missing ref means a genuinely new
  /// operation" semantics:
  ///
  ///   - instance no longer pending (retired / stale)  → throw, zero wire
  ///   - instance belongs to another account namespace → throw, zero wire
  ///   - replay body mismatches the recorded fingerprint → throw, zero wire
  ///   - missing fresh secrets for a scrubbed operation → throw, zero wire
  ///   - NEVER begin(), NEVER mint a new Idempotency-Key, NEVER silently
  ///     replace the selected instance with a new operation.
  ///
  /// An explicit user request to resume A must never silently become B.
  Future<http.Response> postFinancialRecovered(
    DurableOperation op, {
    Map<String, dynamic>? freshSecrets,
    bool requireAuth = true,
    Map<String, String>? headers,
  }) async {
    if (!op.replaySafe) {
      // Synthetic-fingerprint instance (e.g. a storefront cart
      // fingerprint): the snapshot is NOT the wire request. Generic replay
      // would send a materially different body — FAIL CLOSED, zero wire.
      throw DurableOperationNotReplayableException(op.operationId);
    }
    final account = await operationAccount(failClosed: requireAuth);

    // Reconstruct the EXACT wire body: the scrubbed snapshot plus freshly
    // gathered secrets (whose fields and values were never persisted).
    final replay = Map<String, dynamic>.from(op.request);
    if (op.secretFields.isNotEmpty) {
      if (freshSecrets == null) {
        throw ArgumentError(
          'Operation "${op.type}" requires fresh step-up credentials '
          '(${op.secretFields.join(', ')}) — the durable record never '
          'persists them; gather them from the user and pass freshSecrets.',
        );
      }
      for (final f in op.secretFields) {
        if (!freshSecrets.containsKey(f)) {
          throw ArgumentError(
            'Fresh step-up credentials are missing "$f" for operation '
            '"${op.type}".',
          );
        }
        replay[f] = freshSecrets[f];
      }
    } else if (freshSecrets != null && freshSecrets.isNotEmpty) {
      throw ArgumentError(
        'Operation "${op.type}" carries no secret fields; freshSecrets '
        'must be empty.',
      );
    }
    // Identity-carrying placeholders (clientRequestId / idempotencyKey) in
    // the stored snapshot are rewritten to the instance's OWN key — the
    // same one-identity-everywhere rule as postFinancial.
    if (replay.containsKey('clientRequestId')) {
      replay['clientRequestId'] = op.key;
    }
    if (replay.containsKey('idempotencyKey')) {
      replay['idempotencyKey'] = op.key;
    }

    // EXACT resolution: the instance must still be pending in THIS account
    // namespace and the replay must match its recorded fingerprint.
    // DurableOperationNotFoundException (stale/retired/other namespace) and
    // DurableOperationFingerprintMismatchException propagate — this path
    // NEVER catches them into a begin().
    final resolved = await DurableOperationRegistry.retry(
      op.operationId,
      account: account,
      request: replay,
    );

    return _transmitResolved(
      resolved,
      account,
      body: replay,
      ref: null,
      requireAuth: requireAuth,
      headers: headers,
      begunHere: false,
    );
  }

  /// The shared wire transmit + durable disposition of one RESOLVED
  /// instance: send with the instance's key, then retire/retain per the
  /// disposition contract (2xx and definitive pre-economic 4xx retire;
  /// 401/409/429, 5xx and network loss retain).
  ///
  /// [begunHere] is true when this call began the instance, so this is its
  /// first and only transmission.
  Future<http.Response> _transmitResolved(
    DurableOperation op,
    String account, {
    required Map<String, dynamic> body,
    FinancialOperationRef? ref,
    required bool requireAuth,
    Map<String, String>? headers,
    required bool begunHere,
  }) async {
    final key = op.key;
    if (body.containsKey('clientRequestId')) {
      body['clientRequestId'] = key; // one identity, everywhere
    }
    try {
      final response = await post(
        op.endpoint,
        body,
        headers: headers,
        requireAuth: requireAuth,
        idempotencyKey: key,
      );
      // 2xx: the authoritative outcome is in hand — terminal.
      await DurableOperationRegistry.retire(op.operationId, account: account);
      if (ref != null) ref.operationId = null;
      return response;
    } on ApiException catch (e) {
      final code = e.statusCode;
      final definitivePreEconomic4xx =
          code >= 400 &&
          code < 500 &&
          code != 401 &&
          code != 409 &&
          code != 429;
      final unknownServerState = code >= 500;
      if (definitivePreEconomic4xx && !unknownServerState) {
        await DurableOperationRegistry.retire(op.operationId, account: account);
        if (ref != null) ref.operationId = null;
      }
      // 401 / 409 / 429 AND every 5xx: the instance stays pending — the
      // mutation may have committed; the retry MUST reuse the same key.
      rethrow;
    } on SecondFactorStop catch (stop) {
      // The second factor was not given or not accepted, so every request
      // of this call was refused before anything ran.
      if (begunHere) {
        // Its only transmission: nothing to resume. Retire it, so a
        // corrected request is a new operation, not a locked-out one.
        await DurableOperationRegistry.retire(op.operationId, account: account);
        if (ref != null) ref.operationId = null;
        rethrow;
      }
      // Resumed: an earlier attempt may have committed with its answer
      // lost, and only this key can find out. Keep it, and say so.
      throw stop.onResumedOperation();
    } catch (_) {
      // Timeout / connection loss: the operation may have committed
      // server-side. The durable instance survives — the retry reuses the
      // same key.
      rethrow;
    }
  }

  /// PUT, with the same second-factor handling as [post] (paying a friend's
  /// request is a PUT behind require2FA).
  Future<http.Response> put(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) => _guardedPut(endpoint, body, headers: headers, requireAuth: requireAuth);

  Future<http.Response> _guardedPut(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    bool Function()? current,
  }) async {
    if (AppConfig.demoMode) {
      final m = await DemoServer.put(endpoint, body);
      if (m != null) return m;
    }
    return SecondFactorGate.send(
      endpoint: endpoint,
      body: body,
      attempt: (b, extraHeaders) => _putOnce(
        endpoint,
        b,
        headers: {...?headers, ...extraHeaders},
        current: current,
        requireAuth: requireAuth,
      ),
      requestGrant: (grantBody) => _postOnce(
        SecondFactorCodes.grantPath,
        grantBody,
        requireAuth: requireAuth,
      ),
    );
  }

  /// A device token can arrive after the person who requested it has left.
  /// Check again after secure storage and on any authenticated replay.
  Future<http.Response> registerPushToken(
    String token,
    bool Function() current,
  ) => _guardedPut('/auth/fcm-token', {'fcmToken': token}, current: current);

  /// One PUT on the wire: no second-factor handling.
  Future<http.Response> _putOnce(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    bool Function()? current,
  }) async {
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      'ngrok-skip-browser-warning': 'true',
      ...?headers,
    };
    return _executeWithRefresh(() async {
      if (requireAuth) {
        final token = await _storage.read(key: 'auth_token');
        if (current != null && (token == null || token.isEmpty || !current())) {
          throw ApiException(message: 'Your sign-in changed.', statusCode: 401);
        }
        if (token != null) requestHeaders['Authorization'] = 'Bearer $token';
      }
      final response = await _client
          .put(
            Uri.parse('$baseUrl$endpoint'),
            headers: Map.of(requestHeaders),
            body: jsonEncode(body),
          )
          .timeout(AppConfig.requestTimeout);
      return _handleResponse(response);
    });
  }

  Future<http.Response> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (AppConfig.demoMode) {
      final m = await DemoServer.patch(endpoint, body);
      if (m != null) return m;
    }
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      'ngrok-skip-browser-warning': 'true',
      ...?headers,
    };
    return _executeWithRefresh(() async {
      if (requireAuth) {
        final token = await _storage.read(key: 'auth_token');
        if (token != null) requestHeaders['Authorization'] = 'Bearer $token';
      }
      final response = await _client
          .patch(
            Uri.parse('$baseUrl$endpoint'),
            headers: Map.of(requestHeaders),
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(AppConfig.requestTimeout);
      return _handleResponse(response);
    });
  }

  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) => _delete(endpoint, headers: headers, requireAuth: requireAuth);

  /// A delete that proves who asks, or says what to delete, in its body.
  Future<http.Response> deleteWith(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) => _delete(endpoint, body: body, headers: headers);

  Future<http.Response> _delete(
    String endpoint, {
    Map<String, String>? headers,
    Map<String, dynamic>? body,
    bool requireAuth = true,
  }) async {
    if (AppConfig.demoMode) {
      final m = await DemoServer.delete(endpoint);
      if (m != null) return m;
    }
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      'ngrok-skip-browser-warning': 'true',
      ...?headers,
    };
    return _executeWithRefresh(() async {
      if (requireAuth) {
        final token = await _storage.read(key: 'auth_token');
        if (token != null) requestHeaders['Authorization'] = 'Bearer $token';
      }
      final response = await _client
          .delete(
            Uri.parse('$baseUrl$endpoint'),
            headers: Map.of(requestHeaders),
            body: body == null ? null : jsonEncode(body),
          )
          .timeout(AppConfig.requestTimeout);
      return _handleResponse(response);
    });
  }

  Future<http.Response> multipart(
    String endpoint,
    http.MultipartRequest request, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    return _executeWithRefresh(() async {
      final token = await _storage.read(key: 'auth_token');
      if (token != null) request.headers['Authorization'] = 'Bearer $token';
      final streamedResponse = await request.send().timeout(timeout);
      final responseData = await http.Response.fromStream(streamedResponse);
      return _handleResponse(responseData);
    });
  }

  /// A multipart stream can only be sent once. Reopen the file on a
  /// confirmed token renewal and never return an old member's upload.
  Future<http.Response> uploadFile(
    Future<http.MultipartRequest> Function() build,
  ) {
    final session = _session;
    void checkSession() {
      if (_session != session) {
        throw ApiException(
          message: 'Your sign-in changed. Try again.',
          statusCode: 401,
        );
      }
    }

    return _executeWithRefresh(() async {
      final request = await build();
      final token = await _storage.read(key: 'auth_token');
      checkSession();
      if (token == null || token.isEmpty) {
        throw ApiException(
          message: 'Sign in to upload a file.',
          statusCode: 401,
        );
      }
      request.headers['Authorization'] = 'Bearer $token';
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 60));
      checkSession();
      return _handleResponse(response);
    });
  }

  http.Response _handleResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    if (response.statusCode == 429) {
      // A 429 is not always a rate limiter. The app-unlock endpoints answer a
      // spent attempt budget with 429 + PIN_LOCKED/CHALLENGE_LOCKED; dropping
      // the body would turn "your PIN is locked" into "slow down".
      Map<String, dynamic>? lockedBody;
      String? lockedCode;
      try {
        final parsed = jsonDecode(response.body);
        if (parsed is Map<String, dynamic>) {
          lockedBody = parsed;
          lockedCode = parsed['code']?.toString();
        }
      } on FormatException {
        // No structured body: it is a genuine rate limit.
      }
      throw ApiException(
        message: lockedCode == null
            ? 'Slow down! Too many requests. Please wait a moment and try again.'
            : (lockedBody?['message']?.toString() ?? lockedCode),
        statusCode: 429,
        code: lockedCode,
        body: lockedBody,
      );
    }
    var message = 'Request failed with status ${response.statusCode}';
    List<String>? errors;
    String? code;
    Map<String, dynamic>? body;
    try {
      final errorData = jsonDecode(response.body);
      if (errorData is Map<String, dynamic>) {
        body = errorData;
        message = errorData['message']?.toString() ?? message;
        code = errorData['code']?.toString();
        if (errorData['errors'] is List) {
          errors = List<String>.from(errorData['errors']);
        }
      }
    } on FormatException {
      // No JSON body: the status line is all the server said.
    }
    throw ApiException(
      message: message,
      statusCode: response.statusCode,
      errors: errors,
      code: code,
      body: body,
    );
  }

  Future<_Refresh> _tryRefreshToken() async {
    final session = _session;
    final running = _refreshes[_client];
    if (running != null && running.session == session) return running.answer;
    late final _RefreshRun run;
    run = _RefreshRun(
      session,
      _doRefresh(session).whenComplete(() {
        if (identical(_refreshes[_client], run)) _refreshes[_client] = null;
      }),
    );
    _refreshes[_client] = run;
    return run.answer;
  }

  Future<_Refresh> _doRefresh(int session) async {
    try {
      final refreshToken = await _storage.read(key: 'refresh_token');
      if (session != _session || refreshToken == null || refreshToken.isEmpty) {
        return _Refresh.refused;
      }
      final response = await _client
          .post(
            Uri.parse('$baseUrl/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': refreshToken}),
          )
          .timeout(const Duration(seconds: 15));
      if (await _storage.read(key: 'refresh_token') != refreshToken ||
          session != _session) {
        return _Refresh.refused;
      }
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        final newAccess = (body['accessToken'] ?? body['token'])?.toString();
        final newRefresh = body['refreshToken']?.toString();
        if (newAccess == null || newAccess.isEmpty) {
          return _Refresh.unreachable;
        }
        await _storage.write(key: 'auth_token', value: newAccess);
        if (session != _session) return _Refresh.refused;
        if (newRefresh != null && newRefresh.isNotEmpty) {
          await _storage.write(key: 'refresh_token', value: newRefresh);
        }
        if (session != _session) return _Refresh.refused;
        try {
          await SocketService.instance.forceReconnect();
        } catch (e) {
          debugPrint('[ApiClient] Socket re-auth reconnect failed: $e');
        }
        debugPrint(
          '[ApiClient] Token silently refreshed and socket auth rotated.',
        );
        return _Refresh.renewed;
      }
      // Only a refusal ends the session. A busy or broken server (429, 5xx)
      // has said nothing about it, so the stored session stays.
      if (!sessionRefusedBy(response.statusCode)) return _Refresh.unreachable;
      await clearAuthData();
      return _Refresh.refused;
    } catch (e) {
      debugPrint('[ApiClient] Token refresh error: $e');
      return _Refresh.unreachable;
    }
  }

  /// Whether an answer means "this session is not allowed".
  static bool sessionRefusedBy(int statusCode) =>
      statusCode == 401 || statusCode == 403;

  /// Ends the stored session. Completes once this device's credentials are
  /// cleared; the server is then told to revoke the old refresh token.
  ///
  /// The clear must come BEFORE the network call: clearing after a slow
  /// revoke would delete the credentials of a login made in the meantime.
  Future<void> logout() async {
    sessionChanged();
    if (AppConfig.demoMode) return;
    final session = _session;
    final refreshToken = await _storage.read(key: 'refresh_token');
    if (session != _session) return;
    await clearAuthData();
    if (refreshToken != null && refreshToken.isNotEmpty) {
      unawaited(_revokeRefreshToken(refreshToken));
    }
  }

  Future<void> _revokeRefreshToken(String refreshToken) async {
    try {
      await _client
          .post(
            Uri.parse('$baseUrl/auth/logout'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': refreshToken}),
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint(
        '[ApiClient] Server logout failed (local logout is complete): $e',
      );
    }
  }

  /// Keeps the sign-in a server gave the same account in place of the old one,
  /// which it has just ended.
  Future<void> keepSession({
    required String? accessToken,
    required String? refreshToken,
  }) async {
    if (accessToken == null || accessToken.isEmpty) return;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _storage.write(key: 'refresh_token', value: refreshToken);
    }
    await _storage.write(key: 'auth_token', value: accessToken);
    try {
      await SocketService.instance.forceReconnect();
    } catch (e) {
      debugPrint('[ApiClient] Socket reconnect with a new sign-in failed: $e');
    }
  }

  Future<void> clearAuthData() async {
    sessionChanged();
    await Future.wait([
      _storage.delete(key: 'auth_token'),
      _storage.delete(key: 'refresh_token'),
      _storage.delete(key: 'user_id'),
      _storage.delete(key: 'user_role'),
      _storage.delete(key: 'session_profile'),
    ]);
  }
}

/// Names the kind of phone on every request. The server keeps that name with
/// each sign-in, and it is what the person reads in their list of devices; the
/// plain name of the HTTP library listed every Android phone as an iPhone.
class _PhoneClient extends http.BaseClient {
  _PhoneClient() : _inner = http.Client();

  final http.Client _inner;

  /// Null on the web, where the browser names itself and allows no other name.
  static final String? _name = kIsWeb
      ? null
      : switch (defaultTargetPlatform) {
          TargetPlatform.android => 'Azaman (Android) Flutter',
          TargetPlatform.iOS => 'Azaman (iOS) Flutter',
          _ => null,
        };

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final name = _name;
    if (name != null) request.headers.putIfAbsent('user-agent', () => name);
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

/// How a token refresh ended.
enum _Refresh { renewed, refused, unreachable }

class _RefreshRun {
  _RefreshRun(this.session, this.answer);

  /// The session it was started for. A newer one starts its own.
  final int session;
  final Future<_Refresh> answer;
}

/// The caller's durable retry handle for ONE operation flow.
///
/// [ApiClient.postFinancial] writes the live operation-instance id into the
/// ref BEFORE the first request leaves the device and clears it when the
/// operation reaches a terminal state. Pass the SAME ref on the next
/// attempt of the SAME flow — postFinancial retries the SAME instance and
/// reuses the SAME key (tap-again-to-safely-retry). A materially different
/// body automatically begins a genuinely new instance and leaves the old
/// one untouched and recoverable.
///
/// The account namespace for an AUTHENTICATED financial operation could not
/// be established (secure storage unavailable / empty). FAIL CLOSED: the
/// caller must not send anything and must not mint keys in a substitute
/// ('anon') namespace — the user's pending operations would become
/// invisible and a retry would silently become a NEW operation.
class FinancialAccountUnavailableException implements Exception {
  const FinancialAccountUnavailableException();
  @override
  String toString() =>
      'FinancialAccountUnavailableException: cannot establish the account '
      'namespace for an authenticated financial operation — failing closed';
}

/// The ref is the in-session link; the durable record is the process-death
/// horizon. After process death no ref survives — recovery is EXPLICIT and
/// EXACT: the flow reconstructs the user's request and calls
/// [DurableOperationRegistry.recoverExact] (see its fail-closed contract),
/// binding the unique matching instance id into a fresh ref before
/// submitting. There is deliberately NO "adopt the newest pending operation
/// of the type" helper: that rule (v2's `adoptPending`) could bind the
/// WRONG instance when several operations of one type are outstanding, and
/// the user's reconstruction of an OLDER operation would then open a third
/// identity while the original's key was orphaned — the exact bug this
/// contract exists to prevent.
class FinancialOperationRef {
  /// The live operation instance id, armed by postFinancial. Non-null while
  /// an instance of this flow is unresolved (may still have committed
  /// server-side); null after terminal completion / definitive release.
  String? operationId;

  FinancialOperationRef({this.operationId});
}

class ApiException implements Exception {
  final String message;
  final int statusCode;
  final String? code;
  final List<String>? errors;

  /// The decoded error body, when the server sent one. Unlock challenges need
  /// it: a refused PIN reports `attemptsLeft` beside its `code`, and the UI can
  /// only be honest about how many tries remain if the number survives the
  /// trip. Never used for anything the caller could mistake for success.
  final Map<String, dynamic>? body;

  ApiException({
    required this.message,
    required this.statusCode,
    this.errors,
    this.code,
    this.body,
  });
  @override
  String toString() => errors != null && errors!.isNotEmpty
      ? '$message: ${errors!.join(', ')}'
      : message;
}

/// The access token has run out and the server could not be reached for a new
/// one. The request failed, but the session itself was never refused.
class SessionUnconfirmedException extends ApiException {
  SessionUnconfirmedException(ApiException cause)
    : super(
        message: cause.message,
        statusCode: cause.statusCode,
        errors: cause.errors,
        code: cause.code,
        body: cause.body,
      );
}

final ApiClient apiClient = ApiClient();
final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());
