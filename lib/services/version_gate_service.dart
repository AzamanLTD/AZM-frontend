import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:azaman/config.dart';
import 'package:azaman/services/api_client.dart';

// =============================================================================
// AZAMAN — VERSION GATE SERVICE (Phase Q15-FE)
//
// Calls GET /app-version at the server root (no auth) and inspects the `versionGate` field.
// If the backend signals a minimum version newer than the running client,
// the splash screen blocks with a "Force Update" screen.
// =============================================================================

class VersionGateResult {
  final bool updateRequired;
  final String? minVersion;
  final String? updateUrl;
  final String? message;

  const VersionGateResult({
    required this.updateRequired,
    this.minVersion,
    this.updateUrl,
    this.message,
  });

  /// What our own server demanded when the app started. The update page shows
  /// this and nothing else: a link may not choose its words or its address.
  static VersionGateResult? demanded;

  /// The pages an update may come from.
  static const _homes = {
    'play.google.com',
    'apps.apple.com',
    'azaman.tech',
    'www.azaman.tech',
  };

  /// Where the update is, or null when the address is not one of ours.
  Uri? get page {
    final uri = Uri.tryParse(updateUrl ?? '');
    final ours =
        uri != null &&
        uri.scheme == 'https' &&
        uri.userInfo.isEmpty &&
        uri.port == 443 &&
        _homes.contains(uri.host);
    return ours ? uri : null;
  }

  factory VersionGateResult.noUpdate() =>
      const VersionGateResult(updateRequired: false);
}

class VersionGateService {
  VersionGateService({http.Client? client}) : _client = client;

  final http.Client? _client;

  /// The server answers health checks at its root, not under /api.
  static Uri get policyUri => Uri.parse('${AppConfig.baseUrl}/app-version');
  static Uri get healthUri => Uri.parse('${AppConfig.baseUrl}/health');

  /// The version the store installed. The build constant is only a fallback:
  /// its default is not the version on the store, so a gate that trusted it
  /// would let every old copy through.
  static Future<String> installedVersion() async {
    try {
      final version = (await PackageInfo.fromPlatform()).version.trim();
      if (version.isNotEmpty) return version;
    } catch (e) {
      debugPrint('[VersionGate] installed version unknown: $e');
    }
    return AppConfig.appVersion;
  }

  /// Check the /app-version endpoint and compare the backend's minVersion
  /// against [clientVersion], by default the installed version.
  ///
  /// Returns [VersionGateResult.noUpdate()] if:
  ///   - The endpoint doesn't respond (fail-open so users aren't locked out)
  ///   - There's no versionGate field in the response
  ///   - The client version is >= minVersion
  Future<VersionGateResult> check([String? clientVersion]) async {
    try {
      final client = _client;
      Future<http.Response> read(Uri uri) =>
          client == null ? ApiClient.wire.get(uri) : client.get(uri);
      var response = await read(policyUri);
      // Only older servers lack the dedicated endpoint. Don't double the
      // requests on timeouts, overload or a deliberately empty policy.
      if (response.statusCode == 404) response = await read(healthUri);
      if (response.statusCode != 200) return VersionGateResult.noUpdate();

      final data = jsonDecode(response.body);
      final versionGate = data['versionGate'];

      if (versionGate == null || versionGate is! Map<String, dynamic>) {
        return VersionGateResult.noUpdate();
      }

      final minVersion = versionGate['minVersion'] as String?;
      final updateUrl = versionGate['updateUrl'] as String?;
      final message = versionGate['message'] as String?;

      if (minVersion == null || minVersion.isEmpty) {
        return VersionGateResult.noUpdate();
      }

      // Read only once the server names a minimum.
      final needsUpdate = _isVersionLessThan(
        clientVersion ?? await installedVersion(),
        minVersion,
      );

      return VersionGateResult(
        updateRequired: needsUpdate,
        minVersion: minVersion,
        updateUrl: updateUrl,
        message: message,
      );
    } catch (e) {
      // Fail-open: if the policy is unreachable, don't block the user.
      debugPrint('[VersionGate] Health check failed (fail-open): $e');
      return VersionGateResult.noUpdate();
    }
  }

  /// Simple semver comparison: returns true if [current] < [minimum].
  /// Splits on "." and compares major/minor/patch numerically.
  bool _isVersionLessThan(String current, String minimum) {
    final currentParts = _parseSemver(current);
    final minimumParts = _parseSemver(minimum);

    for (int i = 0; i < 3; i++) {
      if (currentParts[i] < minimumParts[i]) return true;
      if (currentParts[i] > minimumParts[i]) return false;
    }
    return false; // equal versions — no update needed
  }

  /// Parse a version string like "1.2.3" into [major, minor, patch].
  /// Handles missing parts gracefully (defaults to 0).
  List<int> _parseSemver(String version) {
    final parts = version.split('.');
    return [
      parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 0) : 0,
      parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
      parts.length > 2 ? (int.tryParse(parts[2]) ?? 0) : 0,
    ];
  }
}

/// Singleton instance
final VersionGateService versionGateService = VersionGateService();
