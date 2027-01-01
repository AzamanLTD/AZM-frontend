// =============================================================================
// AZAMAN — GOROUTER AUTH GUARD
//
// Global flag updated by AuthProvider when auth state changes.
// The GoRouter redirect callback reads this synchronously to gate
// deep-linked routes. Public routes (splash, susu invite) are exempt
// (see the redirect in app_router.dart).
// =============================================================================

/// This is the only way to give the global GoRouter synchronous access
/// to auth state without converting it to a Riverpod provider.
class AuthGuard {
  /// Global auth flag — set by AuthProvider on login/logout.
  static bool _authenticated = false;
  static String? _owner;
  static Map<String, bool>? _setup;

  static bool get isAuthenticated => _authenticated;
  static set isAuthenticated(bool value) {
    _authenticated = value;
    if (!value) {
      _owner = null;
      _setup = null;
    }
  }

  /// Protect navigation even when a notification or restored link has no
  /// onboarding extras. Only the server can authorize account operations.
  static Map<String, bool>? get requiredSetup => _authenticated ? _setup : null;

  static void bindIdentity(String owner, Map<String, bool>? setup) {
    _owner = owner;
    _setup = setup;
  }

  static void updateIdentity(String owner, Map<String, bool>? setup) {
    if (_owner == owner) _setup = setup;
  }
}
