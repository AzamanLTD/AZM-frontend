// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: PERMISSIONS
//
// The two permissions the note asks for inside the flow, each at its own beat
// (notifications, contacts). Location is NOT asked here: the note leaves it to
// the first nearby feature that needs it.
//
// The real implementation uses the plugins already in pubspec
// (firebase_messaging, flutter_contacts); no new plugin was added. The
// controller only sees [OnboardingPermissions], so it is tested with a fake.
// =============================================================================

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as fc;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/contact_service.dart';

enum OnboardingPermission { notifications, contacts }

/// Whether the step is worth showing.
enum PermissionAvailability {
  /// The system has not been asked, or (contacts) the lookup can still run.
  askable,

  /// Already decided: asking again would do nothing, so the step is skipped.
  decided,

  /// This device or build cannot do it.
  unavailable,
}

enum PermissionOutcome {
  granted,
  denied,
  unavailable,

  /// Contacts only: allowed, but the lookup itself failed.
  lookupFailed,
}

class PermissionResult {
  const PermissionResult(
    this.outcome, {
    this.friendsFound,
    this.noNumber = false,
  });
  final PermissionOutcome outcome;

  /// Contacts only: how many of the chosen contacts are on Azaman. Null is
  /// unknown ("—").
  final int? friendsFound;

  /// Contacts only: the chosen contact had no number to check.
  final bool noNumber;
}

abstract class OnboardingPermissions {
  Future<PermissionAvailability> availability(OnboardingPermission p);
  Future<PermissionResult> request(OnboardingPermission p);
}

class PluginOnboardingPermissions implements OnboardingPermissions {
  const PluginOnboardingPermissions();

  @override
  Future<PermissionAvailability> availability(OnboardingPermission p) async {
    try {
      switch (p) {
        case OnboardingPermission.notifications:
          final s = await FirebaseMessaging.instance.getNotificationSettings();
          return s.authorizationStatus == AuthorizationStatus.notDetermined
              ? PermissionAvailability.askable
              : PermissionAvailability.decided;
        case OnboardingPermission.contacts:
          // The iOS picker needs no permission, so it can always be offered.
          if (defaultTargetPlatform == TargetPlatform.iOS) {
            return PermissionAvailability.askable;
          }
          final s = await fc.FlutterContacts.permissions.check(
            fc.PermissionType.read,
          );
          return switch (s) {
            fc.PermissionStatus.notDetermined ||
            fc.PermissionStatus.granted ||
            fc.PermissionStatus.limited => PermissionAvailability.askable,
            _ => PermissionAvailability.decided,
          };
      }
    } catch (_) {
      return PermissionAvailability.unavailable;
    }
  }

  @override
  Future<PermissionResult> request(OnboardingPermission p) async {
    try {
      switch (p) {
        case OnboardingPermission.notifications:
          final s = await FirebaseMessaging.instance.requestPermission(
            alert: true,
            badge: true,
            sound: true,
          );
          final ok =
              s.authorizationStatus == AuthorizationStatus.authorized ||
              s.authorizationStatus == AuthorizationStatus.provisional;
          return PermissionResult(
            ok ? PermissionOutcome.granted : PermissionOutcome.denied,
          );
        case OnboardingPermission.contacts:
          // The service opens the system picker for one person and sends
          // only that person's numbers.
          final r = await ContactService.instance.discoverExistingMembers();
          return switch (r.status) {
            ContactDiscoveryStatus.permissionDenied => const PermissionResult(
              PermissionOutcome.denied,
            ),
            ContactDiscoveryStatus.failed => const PermissionResult(
              PermissionOutcome.lookupFailed,
            ),
            ContactDiscoveryStatus.noNumbers => const PermissionResult(
              PermissionOutcome.granted,
              noNumber: true,
            ),
            ContactDiscoveryStatus.ok => PermissionResult(
              PermissionOutcome.granted,
              friendsFound: r.matches.length,
            ),
          };
      }
    } catch (_) {
      return const PermissionResult(PermissionOutcome.unavailable);
    }
  }
}

final onboardingPermissionsProvider = Provider<OnboardingPermissions>(
  (ref) => const PluginOnboardingPermissions(),
);
