// =============================================================================
// AZAMAN — LABS: THE FLAG REGISTRY
//
// Unfinished or experimental features ship behind a labs flag. Every flag
// has a stable id, a plain name, a plain description, and is OFF by default.
// A member can turn a flag on in Settings > Labs; a server value can later
// override the member's choice (see `labs_provider.dart`).
//
// HARD RULE: a lab flag may only change how something looks or whether an
// unfinished experience is shown. It must never unlock, enable, skip or
// loosen a money action (pay, send, top up, withdraw, escrow, refunds,
// limits, unlock steps). Money behaviour is decided by the server and by the
// existing capability checks, never by a switch on the phone. A test scans
// this registry for money wording to keep that honest.
// =============================================================================

import 'package:flutter/foundation.dart';

import 'package:azaman/config.dart';

/// One switchable lab feature.
@immutable
class LabFlag {
  const LabFlag({
    required this.id,
    required this.name,
    required this.description,
    this.testerOnly = false,
  });

  /// Stable key, used for storage and for a future server override.
  /// Lower snake case. Never rename a shipped id.
  final String id;

  /// Short plain-language name shown in Settings.
  final String name;

  /// One or two sentences saying what turning it on changes.
  final String description;

  /// True for a flag that is only for testers: it is not offered, and not
  /// honoured, in a production build.
  final bool testerOnly;

  /// Every lab flag is off until the member (or the server) says otherwise.
  /// This is a constant on purpose: there is no way to ship a flag that is
  /// on by default. A feature that is ready should lose its flag instead.
  bool get defaultEnabled => false;
}

/// Ids as constants, so feature code never types a string by hand.
abstract final class LabIds {
  static const liveActivities = 'live_activities';
  static const newVisualEffects = 'new_visual_effects';
  static const redesignPreviews = 'redesign_previews';
  static const conversationOnboarding = 'conversation_onboarding';
  static const storeRewards = 'store_rewards';
  static const fullEditionPreview = 'full_edition_preview';
}

/// Every flag the app knows about, in the order Settings shows them.
const List<LabFlag> kLabFlags = [
  LabFlag(
    id: LabIds.liveActivities,
    name: 'Live activities',
    description:
        'Shows order and ride progress as a live card on your lock screen '
        'and in the status area. Still being built; it may be incomplete.',
  ),
  LabFlag(
    id: LabIds.newVisualEffects,
    name: 'New visual effects',
    description:
        'Turns on visual effects that are not finished yet. They follow your '
        'motion settings and stay still when reduced motion is on.',
  ),
  LabFlag(
    id: LabIds.redesignPreviews,
    name: 'Redesign previews',
    description:
        'Shows the new layout of screens that are being redesigned. Turn it '
        'off to go back to the current layout.',
  ),
  LabFlag(
    id: LabIds.conversationOnboarding,
    name: 'Conversation sign-up',
    description:
        'Creating an account becomes a short conversation, one question at a '
        'time. Still being built; some steps are not connected yet.',
  ),
  LabFlag(
    id: LabIds.storeRewards,
    name: 'Store rewards',
    description:
        'Adds a Rewards page with your progress at the stores you order from, '
        'your vouchers and the weekly draw. Still being built; stores may not '
        'offer rewards yet.',
  ),
  LabFlag(
    id: LabIds.fullEditionPreview,
    name: 'Full edition preview',
    description:
        'Shows the features that are held back in the launch edition, so '
        'testers can see them. Only for test builds. The server still '
        'decides what your account may do.',
    testerOnly: true,
  ),
];

/// The flags this build offers: testers-only flags are left out of production.
List<LabFlag> get visibleLabFlags => [
  for (final f in kLabFlags)
    if (!f.testerOnly || !AppConfig.isProduction) f,
];

/// The flag with [id], or null when the id is not registered.
LabFlag? labFlagById(String id) {
  for (final f in kLabFlags) {
    if (f.id == id) return f;
  }
  return null;
}
