// lib/router/pending_deep_link.dart
// =============================================================================
// A link that arrived before the user was signed in.
//
// Shared links (a business, a trip, a table, a person, a referral) can
// open the app while nobody is signed in. The router sends the user to the
// splash/sign-in first; without this, the link was simply lost. The router
// holds the link here, and the app shell opens it once the user lands on it
// (every sign-in path — splash, password, phone, SSO — ends on the shell).
//
// A referral link (/invite/<code>) has no page of its own: its code is held
// for the sign-up screen's referral field.
// =============================================================================

/// The web domain the app's links live on (owner: azaman.tech, 24 Dec 2026).
/// Every shared link is built from it; the Android intent filters and the
/// iOS associated domains point at the same host.
const String kAzamanLinkHost = 'azaman.tech';
const String kAzamanLinkBase = 'https://$kAzamanLinkHost';

/// Every address that is ours. Links made before the move are on azaman.me and
/// keep working.
const Set<String> kAzamanWebHosts = {
  kAzamanLinkHost,
  'www.$kAzamanLinkHost',
  'azaman.me',
  'www.azaman.me',
};

/// True for a link on our website, with or without www.
bool isAzamanWebLink(Uri uri) =>
    uri.scheme == 'https' &&
    kAzamanWebHosts.contains(uri.host) &&
    uri.userInfo.isEmpty &&
    uri.port == 443;

class PendingDeepLink {
  PendingDeepLink._();

  static String? _location;
  static String? _referralCode;

  /// The paths a shared link can open.
  static const deepLinkablePrefixes = <String>[
    '/business/',
    '/ride/',
    '/storefront/',
    '/susu/invite/',
    '/invite/',
    '/id/',
    '/user/',
    '/t/',
    '/table/',
    '/r/',
  ];

  static bool isDeepLinkable(String path) =>
      deepLinkablePrefixes.any(path.startsWith);

  /// Hold a link to open after sign-in. A referral link keeps only its code.
  static void hold(Uri uri) {
    final path = uri.path;
    if (path.startsWith('/invite/')) {
      final code = path.substring('/invite/'.length).split('/').first.trim();
      if (code.isNotEmpty) _referralCode = code;
      return;
    }
    if (isDeepLinkable(path)) {
      if (path.startsWith('/business/') &&
          uri.queryParametersAll.containsKey('collection') &&
          collectionTarget(uri) == null) {
        _location = null;
        return;
      }
      _location = uri.hasQuery ? '$path?${uri.query}' : path;
    }
  }

  static bool get hasPendingLocation => _location != null;

  /// The held link, once (the shell opens it).
  static String? take() {
    final l = _location;
    _location = null;
    return l;
  }

  /// The referral code from an /invite/ link, if one arrived (not cleared:
  /// the sign-up screen may be shown more than once).
  static String? get referralCode => _referralCode;

  static void clearForTest() {
    _location = null;
    _referralCode = null;
  }
}

bool validDepartureId(String id) =>
    RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id);

final _businessCode = RegExp(r'^BIZ-[a-zA-Z0-9_-]+$');
final _collectionId = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');

/// Stable published tile identity only. A collection is never an order.
String? collectionLocation(String bizId, String id) {
  if (!_businessCode.hasMatch(bizId) || !_collectionId.hasMatch(id)) {
    return null;
  }
  return '/business/$bizId?collection=$id&v=1';
}

/// The OS router receives a relative address. Chat also verifies the host.
/// A mixed or unsupported target must never resolve to the default shelf.
String? collectionTarget(Uri uri) {
  if ((uri.hasAuthority || uri.hasScheme) && !isAzamanWebLink(uri)) return null;
  final parts = uri.pathSegments;
  final query = uri.queryParametersAll;
  final ids = query['collection'];
  final versions = query['v'];
  if (uri.hasFragment ||
      !uri.path.startsWith('/business/') ||
      parts.length != 2 ||
      query.length != 2 ||
      ids == null ||
      ids.length != 1 ||
      versions == null ||
      versions.length != 1 ||
      versions.single != '1' ||
      collectionLocation(parts.last, ids.single) == null) {
    return null;
  }
  return ids.single;
}

/// Only public Marketplace pages from our verified domain open inside chat.
/// Reconstruct the location from public identifiers, dropping unrelated data.
String? marketplaceLocation(Uri uri) {
  if (!isAzamanWebLink(uri)) return null;
  final parts = uri.pathSegments;
  if (uri.queryParametersAll.containsKey('collection')) {
    final id = collectionTarget(uri);
    return id == null ? null : collectionLocation(parts.last, id);
  }
  if (parts.length == 2 &&
      parts.first == 'ride' &&
      validDepartureId(parts.last)) {
    return '/ride/${parts.last}';
  }
  if (parts.length != 2 ||
      parts.first != 'business' ||
      !_businessCode.hasMatch(parts.last)) {
    return null;
  }
  final targets = ['product', 'room'].where(uri.queryParametersAll.containsKey);
  if (targets.isEmpty) return uri.path;
  if (targets.length != 1) return null;
  final kind = targets.single;
  final ids = uri.queryParametersAll[kind]!;
  if (ids.length != 1 ||
      !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(ids.single)) {
    return null;
  }
  final id = ids.single;
  return Uri(
    path: '/business/${parts.last}',
    queryParameters: {kind: id},
  ).toString();
}

/// Plain store links never contain a product, booking or checkout action.
String? storefrontLink(String text) {
  final uri = Uri.tryParse(text);
  if (uri == null || uri.hasQuery || uri.hasFragment) return null;
  final path = marketplaceLocation(uri);
  return path != null && path.startsWith('/business/') ? path : null;
}
