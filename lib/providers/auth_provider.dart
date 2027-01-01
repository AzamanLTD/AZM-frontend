// =============================================================================
// =============================================================================
// AZAMAN V2 — AUTH PROVIDER  (Riverpod-native exports)
// AZAMAN V2 — AUTH PROVIDER  (Riverpod-native exports)
//
//
// Phase 0a migration: the ChangeNotifier class is preserved verbatim so that
// Phase 0a migration: the ChangeNotifier class is preserved verbatim so that
// all existing legacy callsites (Provider.of, Consumer<AuthProvider>) keep
// all existing legacy callsites (Provider.of, Consumer<AuthProvider>) keep
// working until Phase 0b lands the mechanical mass-migration. The new
// `authProvider` and `authStateProvider` exports are the canonical Riverpod
// handles — every NEW callsite must read state through these.
//
// Riverpod consumption pattern (mandatory in all NEW code):
//   final auth = ref.watch(authProvider);                      // listens
//   ref.read(authProvider).setSessionFromLogin(loginUser);     // imperative
//
// Granular reads (V2 §3 immutability + select() doctrine):
//   final isVendor = ref.watch(authProvider.select((a) => a.isVendor));
//   final balance  = ref.watch(currentUserProvider.select((u) => u?.azmBalance));
//
// "Phantom user" hardening from the previous Polish Sprint is preserved.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/launcher_drafts.dart';
import 'package:azaman/services/deposit_continuations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/config.dart';
import 'package:azaman/services/account_setup_check.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/services/push_notification_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/support_service.dart';
import 'package:azaman/router/auth_guard.dart';

enum AuthStatus {
  idle,
  loading,
  authenticated,
  profileNotFound,
  unauthenticated,
  error,
}

class AuthProvider with ChangeNotifier {
  AuthProvider({this.ref, ApiClient? client}) : _api = client ?? apiClient;
  final Ref? ref;
  final ApiClient _api;
  User? _user;
  AuthStatus _status = AuthStatus.idle;
  String? _error;
  int _hydrationGeneration = 0;

  /// Bumped by every login, so a logout still waiting on storage can tell
  /// that a newer session has replaced the one it was asked to end.
  int _sessionGeneration = 0;

  /// Bumped by every confirmed picture change, so a profile read that started
  /// before the change cannot put the old picture back.
  int _pictureRevision = 0;
  bool _isDisposed = false;

  /// True when the app was opened on the stored session because the server
  /// has not answered yet. [confirmSession] clears it.
  bool _sessionUnconfirmed = false;

  /// True once the server was asked about that session and nobody answered.
  bool _outOfReach = false;

  /// Whether the server has answered for this identity since it signed in.
  bool _profileConfirmed = false;
  bool get sessionUnconfirmed => _sessionUnconfirmed;
  bool get serverOutOfReach => _outOfReach;

  User? get user => _user;
  AuthStatus get status => _status;
  String? get error => _error;
  String? get token => _user?.token;
  bool get isAuthenticated =>
      _user != null && _status == AuthStatus.authenticated;
  bool get isLoading => _status == AuthStatus.loading;
  bool get profileNotFound => _status == AuthStatus.profileNotFound;
  String get role => (_user?.role ?? 'USER').toUpperCase();
  bool get isVendor => role == 'VENDOR';
  bool get isAdmin => role == 'ADMIN';
  bool get isUser => role == 'USER';

  static final ValueNotifier<AuthSnapshot> snapshot =
      ValueNotifier<AuthSnapshot>(
        const AuthSnapshot(user: null, status: AuthStatus.idle),
      );

  void _publish() {
    snapshot.value = AuthSnapshot(user: _user, status: _status);
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  /// IDENTITY BOUNDARIES (review follow-up) — every point where the
  /// session identity ends or changes must clear the canonical balance
  /// surface for the OLD identity: readiness back to `unresolved` (the
  /// waiting indicator, never a stale figure), empty BalanceData, zero
  /// USDC projection, and a bumped [balanceEpochProvider] so an in-flight
  /// refresh started by the previous identity can no longer write
  /// balance data, readiness, or a failure mark. The delta baseline in
  /// the hologram card re-anchors automatically because it only keeps a
  /// baseline while readiness is `loaded`.
  void _resetBalanceStateForIdentityBoundary() {
    ChatSounds.sessionChanged();
    ref?.read(balanceEpochProvider.notifier).state =
        (ref?.read(balanceEpochProvider) ?? 0) + 1;
    ref?.read(balanceReadinessProvider.notifier).state =
        BalanceReadiness.unresolved;
    ref?.read(balanceDataProvider.notifier).state = const BalanceData();
    ref?.read(userUsdcBalanceProvider.notifier).state = 0.0;
  }

  Future<AuthStatus> setSessionFromLogin(User loginUser) async {
    ApiClient.sessionChanged();
    final session = ++_sessionGeneration;
    _confirming = null;
    _hydrationGeneration++;
    // IDENTITY BOUNDARIES — a switch to a DIFFERENT user inside one app
    // session must not let the new identity inherit (or briefly render)
    // the previous user's confirmed balance. A SAME-identity call keeps
    // the last confirmed figure so a transient refresh failure does not
    // blank the card.
    final previousIdentity = _user?.id;
    _sessionUnconfirmed = false;
    _outOfReach = false;
    if (previousIdentity != loginUser.id) _profileConfirmed = false;
    if (previousIdentity != loginUser.id) SocketService.instance.disconnect();
    _user = loginUser;
    if (previousIdentity != null && previousIdentity != loginUser.id) {
      _resetBalanceStateForIdentityBoundary();
      // REVIEW FOLLOW-UP P1 — a DIRECT account switch (no logout) is an
      // identity boundary too. The drafts and submitted-deposit
      // continuation authorities are switched to the new user
      /// immediately: the outgoing user's in-memory records vanish
      /// synchronously (they can never render past the boundary), the
      /// new user's records load under a fresh generation, and any
      /// in-flight storage read for the old user completes into the
      /// void. Logout must not be relied on to run before every
      /// switch (SSO and login both land here directly).
      _status = AuthStatus.loading;
      _publish();
      try {
        await ref
            ?.read(launcherDraftsProvider.notifier)
            .switchToUser(loginUser.id);
        if (session != _sessionGeneration) return _status;
        await ref
            ?.read(depositContinuationsProvider.notifier)
            .switchToUser(loginUser.id);
      } catch (_) {
        // Authority switching must never block the session handoff.
      }
    }
    if (session != _sessionGeneration) return _status;
    _status = AuthStatus.loading;
    _error = null;
    _publish();
    final setup = await PendingIdentity.read(loginUser.id);
    if (session != _sessionGeneration) return _status;
    AuthGuard.bindIdentity(loginUser.id, setup);
    await fetchUserDetails();
    if (session == _sessionGeneration && _status == AuthStatus.authenticated) {
      unawaited(syncFcmToken());
    }
    return _status;
  }

  void setUser(User user) => setSessionFromLogin(user);

  Future<void> fetchUserDetails() async {
    if (_user == null || _user!.token.isEmpty) {
      _status = AuthStatus.unauthenticated;
      AuthGuard.isAuthenticated = false;
      _publish();
      return;
    }
    final generation = ++_hydrationGeneration;
    final pictureRevision = _pictureRevision;
    _error = null;
    // A person who is already in stays in while their profile is read again.
    if (_status != AuthStatus.authenticated) {
      _status = AuthStatus.loading;
      _publish();
    }
    try {
      final response = await _api.get('/auth/me/${_user!.id}');
      if (generation != _hydrationGeneration) return;
      final body = jsonDecode(response.body);
      final Map<String, dynamic> profileJson = body is Map<String, dynamic>
          ? (body['user'] is Map<String, dynamic>
                ? body['user'] as Map<String, dynamic>
                : (body['data'] is Map<String, dynamic>
                      ? body['data'] as Map<String, dynamic>
                      : body))
          : <String, dynamic>{};
      // A successful HTTP status alone cannot confirm this session.
      final id = profileJson['id'];
      if ((id is! String && id is! int) ||
          id.toString().trim().isEmpty ||
          id.toString() != _user!.id ||
          body['success'] == false) {
        throw const FormatException('Unexpected session profile');
      }
      final fresh = User.fromJson({...profileJson, 'token': _user!.token});
      _user = pictureRevision == _pictureRevision
          ? fresh
          : fresh.copyWith(profilePictureUrl: _user!.profilePictureUrl);
      _status = AuthStatus.authenticated;
      AuthGuard.isAuthenticated = true;
      _error = null;
      _sessionUnconfirmed = false;
      _outOfReach = false;
      _profileConfirmed = true;
      unawaited(_saveSessionProfile(_user!));
      if (ref != null) unawaited(SocketService.instance.keepConnected(ref!));
      // A partial profile may confirm the identity without confirming funds.
      final balance = double.tryParse(
        profileJson['availableBalance'].toString(),
      );
      if (balance == null || !balance.isFinite) return;
      ref?.read(balanceDataProvider.notifier).state = BalanceData(
        availableBalance: _user!.availableBalance,
        vendorUnallocatedBalance: _user!.vendorUnallocatedBalance,
        escrowLockedBalance: _user!.escrowLockedBalance,
        disputeEscrowBalance: _user!.disputeEscrowBalance,
        azmBalance: _user!.azmBalance,
      );
      // WORKSTREAM B — the login payload carries server-confirmed
      // balances, so this is an authoritative hydration point too: the
      // card may print the figure (a genuine zero included) instead of
      // the unresolved waiting indicator.
      ref?.read(balanceReadinessProvider.notifier).state =
          BalanceReadiness.loaded;
    } on ApiException catch (e) {
      if (generation != _hydrationGeneration) return;
      if (e.statusCode == 404) {
        debugPrint('[Auth] Profile not found in DB — forcing setup flow.');
        SocketService.instance.disconnect();
        await _api.clearAuthData();
        if (generation != _hydrationGeneration) return;
        _user = null;
        _sessionUnconfirmed = _outOfReach = false;
        // IDENTITY BOUNDARIES — the profile no longer exists; its
        // confirmed balance is no longer renderable.
        _resetBalanceStateForIdentityBoundary();
        _status = AuthStatus.profileNotFound;
        AuthGuard.isAuthenticated = false;
        _error = 'Profile not found. Please complete registration.';
      } else if (e is! SessionUnconfirmedException &&
          ApiClient.sessionRefusedBy(e.statusCode)) {
        debugPrint('[Auth] session refused — clearing it.');
        SocketService.instance.disconnect();
        await _api.clearAuthData();
        if (generation != _hydrationGeneration) return;
        _user = null;
        _sessionUnconfirmed = _outOfReach = false;
        // IDENTITY BOUNDARIES — the session identity is dead.
        _resetBalanceStateForIdentityBoundary();
        _status = AuthStatus.unauthenticated;
        AuthGuard.isAuthenticated = false;
        _error = e.code == 'BANNED'
            ? 'This account is blocked. Contact support for help.'
            : 'Session expired. Please log in again.';
      } else {
        // FINAL PASS §7 — transient failure (network / 5xx / timeout /
        // temporary parsing): an otherwise-authenticated session must NOT
        // be silently invalidated. The GoRouter redirect reads
        // AuthGuard.isAuthenticated synchronously; flipping it here on a
        // blip kicked live users back to '/'. Only an explicit logout, a
        // rejected JWT (401) or a missing profile (404) invalidates.
        debugPrint(
          '[Auth] transient profile-fetch failure '
          '(${e.statusCode}) — keeping authenticated session',
        );
        _status = AuthStatus.authenticated;
        AuthGuard.isAuthenticated = true;
        _markUnconfirmed();
        _error = 'Profile refresh unavailable. Showing last known data.';
      }
    } catch (e) {
      if (generation != _hydrationGeneration) return;
      // FINAL PASS §7 — same rule for non-Api exceptions (socket failures,
      // ClientException, decode blips): keep the session.
      debugPrint(
        '[Auth] transient profile-fetch error — keeping authenticated session',
      );
      _status = AuthStatus.authenticated;
      AuthGuard.isAuthenticated = true;
      _markUnconfirmed();
      _error = 'Could not refresh profile. Check your connection.';
    } finally {
      _publish();
    }
  }

  /// A blip after a good answer is only a missed refresh. Without any answer
  /// yet, the session still has to be checked.
  void _markUnconfirmed() {
    if (_profileConfirmed || AppConfig.demoMode) return;
    _sessionUnconfirmed = true;
    _outOfReach = true;
  }

  static const _storage = FlutterSecureStorage();
  static const _profileKey = 'session_profile';

  /// Keeps who is signed in (never a balance) for opening without a network.
  Future<void> _saveSessionProfile(User user) async {
    if (AppConfig.demoMode) return;
    try {
      await _storage.write(
        key: _profileKey,
        value: jsonEncode({
          'id': user.id,
          'username': user.username,
          'displayName': user.displayName,
          'profilePictureUrl': user.profilePictureUrl,
          'azamanId': user.azamanId,
        }),
      );
    } catch (e) {
      debugPrint('[Auth] could not keep the session profile: $e');
    }
  }

  /// Opens the session kept on this phone, without waiting for the server.
  /// [checkAuthStatus] then asks about it.
  Future<StoredSession> openStoredSession() async {
    final session = _sessionGeneration;
    try {
      final token = await _storage.read(key: 'auth_token');
      final userId = await _storage.read(key: 'user_id');
      if (token == null ||
          token.trim().isEmpty ||
          userId == null ||
          userId.trim().isEmpty) {
        return StoredSession.none;
      }
      final role = await _storage.read(key: 'user_role');
      if (session != _sessionGeneration) return _currentSession;

      await resumeStoredSession(
        User(
          id: userId,
          username: '',
          email: '',
          token: token,
          role: role ?? 'user',
        ),
      );
      return _currentSession;
    } catch (e) {
      debugPrint('[Auth] could not read the stored session: $e');
      return StoredSession.none;
    }
  }

  StoredSession get _currentSession => _user == null
      ? StoredSession.none
      : _user!.profileName.isEmpty
      ? StoredSession.nameless
      : StoredSession.known;

  /// Opens the app on the stored session before the server has answered.
  /// No balance is claimed: it stays unresolved until it does.
  Future<void> resumeStoredSession(User stored) async {
    final session = ++_sessionGeneration;
    _confirming = null;
    _hydrationGeneration++;
    var user = stored;
    try {
      final raw = await _storage.read(key: _profileKey);
      final kept = raw == null ? null : jsonDecode(raw);
      if (kept is Map<String, dynamic> && kept['id'] == stored.id) {
        user = User(
          id: stored.id,
          username: kept['username']?.toString() ?? '',
          displayName: kept['displayName']?.toString(),
          profilePictureUrl: kept['profilePictureUrl']?.toString(),
          azamanId: kept['azamanId']?.toString(),
          email: stored.email,
          token: stored.token,
          role: stored.role,
        );
      }
    } catch (e) {
      debugPrint('[Auth] could not read the session profile: $e');
    }
    final setup = await PendingIdentity.read(user.id);
    if (session != _sessionGeneration) return;
    AuthGuard.bindIdentity(user.id, setup);
    if (_user != null && _user!.id != user.id) {
      SocketService.instance.disconnect();
      _resetBalanceStateForIdentityBoundary();
    }
    _outOfReach = false;
    _user = user;
    _profileConfirmed = false;
    _sessionUnconfirmed = true;
    _status = AuthStatus.authenticated;
    AuthGuard.isAuthenticated = true;
    _error = null;
    _publish();
  }

  Future<bool>? _confirming;

  /// The question to the server that is still on its way, if there is one.
  Future<bool>? get confirming => _confirming;

  /// Asks the server about a session opened without it. Returns false only
  /// when the server refused it.
  Future<bool> confirmSession() {
    final session = _sessionGeneration;
    return _confirming ??= _confirm().whenComplete(() {
      if (session == _sessionGeneration) _confirming = null;
    });
  }

  Future<bool> _confirm() async {
    if (!_sessionUnconfirmed) return _user != null;
    final session = _sessionGeneration;
    await fetchUserDetails();
    if (session != _sessionGeneration) return _user != null;
    if (_user == null) {
      if (session == _sessionGeneration) await _forgetUnsentWork();
      return false;
    }
    if (!_sessionUnconfirmed) unawaited(syncFcmToken());
    return true;
  }

  /// The drafts and unfinished deposits belong to the session that has just
  /// ended. Clearing them never holds up its end.
  Future<void> _forgetUnsentWork() async {
    try {
      await Future.wait([
        if (ref != null)
          ref!.read(launcherDraftsProvider.notifier).clearForLogout(),
        if (ref != null)
          ref!.read(depositContinuationsProvider.notifier).clearForLogout(),
      ]);
    } catch (e) {
      debugPrint('[Auth] could not clear the unsent work: $e');
    }
  }

  /// False only when there is no stored session or the server refused it.
  /// When the server cannot be reached the answer is true and
  /// [sessionUnconfirmed] is set.
  Future<bool> checkAuthStatus() async {
    final session = _sessionGeneration;
    final token = await _storage.read(key: 'auth_token');
    final userId = await _storage.read(key: 'user_id');
    if (session != _sessionGeneration) return _user != null;
    if (token != null &&
        token.trim().isNotEmpty &&
        userId != null &&
        userId.trim().isNotEmpty) {
      if (_user?.id != userId) {
        await openStoredSession();
        if (_user?.id != userId ||
            session + 1 != _sessionGeneration ||
            !_sessionUnconfirmed) {
          return _user != null;
        }
      }
      _sessionUnconfirmed = true;
      return confirmSession();
    }
    SocketService.instance.disconnect();
    _hydrationGeneration++;
    _sessionUnconfirmed = _outOfReach = false;
    _user = null;
    // IDENTITY BOUNDARIES: this is a session end, so the balance surface must
    // reset and the epoch must bump. A later setSessionFromLogin finds
    // `_user == null`, so its different-user guard will not do it, and a new
    // person whose profile fails to load must never see this one's figure.
    _resetBalanceStateForIdentityBoundary();
    _status = AuthStatus.unauthenticated;
    AuthGuard.isAuthenticated = false;
    _publish();
    await Future.wait([_api.clearAuthData(), _forgetUnsentWork()]);
    return _user != null;
  }

  Future<void> logout() async {
    final session = _sessionGeneration;
    _hydrationGeneration++;
    await _api.logout();
    // STALE LOGOUT — a login landed while this logout was waiting. The
    // session on screen now belongs to that login and must be left alone.
    if (session != _sessionGeneration) return;
    if (!AppConfig.demoMode) {
      unawaited(PushNotificationService.instance.forget());
    }
    _sessionGeneration++;
    _confirming = null;
    _sessionUnconfirmed = _outOfReach = _profileConfirmed = false;
    // A profile refresh may have started during the wait; it belongs to
    // the ended session and must not restore it.
    _hydrationGeneration++;
    // Everything up to _publish() runs without a gap, so no login can land
    // halfway through the teardown.
    _user = null;
    // §C.1 identity boundary — every stored launcher draft (and its
    // editable inputs, including any secure-storage fields) is scoped
    // to the outgoing user. Account switches pass through here too, so
    // the next user never inherits the previous user's drafts.
    // Both clears drop their in-memory records synchronously; only the
    // storage part is awaited, after the teardown.
    final clears = <Future<void>>[];
    try {
      clears.add((ref?.read(directHistoryProvider) ?? DirectHistory()).clear());
      final drafts = ref?.read(launcherDraftsProvider.notifier);
      if (drafts != null) clears.add(drafts.clearForLogout());
      final deposits = ref?.read(depositContinuationsProvider.notifier);
      if (deposits != null) clears.add(deposits.clearForLogout());
      final outbox = ref?.read(chatOutboxProvider);
      if (outbox != null) clears.add(outbox.clear());
      final stories = ref?.read(storyOutboxProvider);
      if (stories != null) clears.add(stories.clear());
      ref?.read(supportDraftsProvider).clear();
    } catch (_) {
      // Draft clearing must never block the logout itself.
    }
    // IDENTITY BOUNDARIES — logout ends the session identity: the next
    // session must start from `unresolved`, never the previous user's
    // figure.
    _resetBalanceStateForIdentityBoundary();
    _status = AuthStatus.unauthenticated;
    AuthGuard.isAuthenticated = false;
    _error = null;
    SocketService.instance.disconnect();
    AppConfig.leaveDemoMode();
    _publish();
    try {
      await Future.wait(clears);
    } catch (_) {
      // Draft clearing must never block the logout itself.
    }
  }

  /// Live-update balances. Now accepts the full V2 ledger split — legacy
  /// callers only passing azm/available still work because every parameter
  /// is optional. Phase J (2026-05-25) dropped the legacy `lockedBalance`
  /// parameter; callers should use `escrowLockedBalance` instead.
  void updateBalance({
    double? azmBalance,
    double? availableBalance,
    double? vendorUnallocatedBalance,
    double? escrowLockedBalance,
    double? disputeEscrowBalance,
  }) {
    if (_user == null) return;
    _user = _user!.copyWith(
      azmBalance: azmBalance,
      availableBalance: availableBalance,
      vendorUnallocatedBalance: vendorUnallocatedBalance,
      escrowLockedBalance: escrowLockedBalance,
      disputeEscrowBalance: disputeEscrowBalance,
    );
    _publish();
  }

  void updateRole(String role) {
    if (_user == null) return;
    _user = _user!.copyWith(role: role);
    _publish();
  }

  /// Push a server-confirmed picture into the live user snapshot so every
  /// surface reading `currentUserProvider` / `authProvider` (home header,
  /// settings drawer, etc.) reflects it immediately without a full refetch.
  /// [userId] is the account it belongs to: an answer that lands after an
  /// account switch is dropped.
  void updateProfilePicture(String userId, String url) {
    if (_user?.id != userId || url.isEmpty) return;
    _pictureRevision++;
    if (_user!.profilePictureUrl == url) return;
    _user = _user!.copyWith(profilePictureUrl: url);
    _publish();
  }

  void updateDisplayName(String userId, String name) {
    if (_user?.id != userId) return;
    _user = _user!.copyWith(displayName: name);
    _publish();
  }

  Future<void> syncFcmToken() async {
    if (AppConfig.demoMode ||
        !isAuthenticated ||
        _sessionUnconfirmed ||
        _user!.token.isEmpty) {
      return;
    }
    final session = _sessionGeneration;
    PushNotificationService.instance.onTokenChanged = syncFcmToken;
    try {
      await PushNotificationService.instance.syncToken(
        () =>
            session == _sessionGeneration &&
            isAuthenticated &&
            !_sessionUnconfirmed,
      );
    } catch (e) {
      debugPrint('[Auth] FCM sync failed (non-fatal): $e');
    }
  }
}

/// What this phone knows about the last person who signed in.
enum StoredSession {
  /// Nobody is signed in.
  none,

  /// Somebody is, but the phone has not kept their name.
  nameless,

  /// Somebody is, and Home can greet them.
  known,
}

@immutable
class AuthSnapshot {
  final User? user;
  final AuthStatus status;
  const AuthSnapshot({required this.user, required this.status});
}

// =============================================================================
// RIVERPOD HANDLES (canonical V2 access path)
// =============================================================================

final authProvider = ChangeNotifierProvider<AuthProvider>((ref) {
  return AuthProvider(ref: ref);
});

final currentUserProvider = StreamProvider<User?>((ref) {
  final controller = StreamController<User?>();
  void listener() => controller.add(AuthProvider.snapshot.value.user);
  AuthProvider.snapshot.addListener(listener);
  controller.add(AuthProvider.snapshot.value.user);
  ref.onDispose(() {
    AuthProvider.snapshot.removeListener(listener);
    controller.close();
  });
  return controller.stream;
});

final authStatusProvider = StreamProvider<AuthStatus>((ref) {
  final controller = StreamController<AuthStatus>();
  void listener() => controller.add(AuthProvider.snapshot.value.status);
  AuthProvider.snapshot.addListener(listener);
  controller.add(AuthProvider.snapshot.value.status);
  ref.onDispose(() {
    AuthProvider.snapshot.removeListener(listener);
    controller.close();
  });
  return controller.stream;
});

final isVendorProvider = Provider<bool>((ref) {
  final user = ref.watch(currentUserProvider).value;
  return (user?.role ?? '').toUpperCase() == 'VENDOR';
});

final isAuthenticatedProvider = Provider<bool>((ref) {
  final status = ref.watch(authStatusProvider).value;
  final user = ref.watch(currentUserProvider).value;
  return user != null && status == AuthStatus.authenticated;
});
