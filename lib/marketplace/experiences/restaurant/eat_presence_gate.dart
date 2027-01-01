import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/presence_session_controller.dart';
import 'package:azaman/services/presence/presence_session.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/visual/az_tier.dart';
import 'eat_beacon_plate.dart';

/// A beacon confirms a branch. It never grants access to a table or its bill.
/// If the storefront has no chosen branch, bind the subsequent table check to
/// the location in the returned session.
bool eatPresenceMatches(
  PresenceSession session,
  String businessId,
  String? locationId,
) =>
    session.receiptLocation &&
    session.businessId == businessId &&
    (locationId == null || locationId == session.locationId) &&
    session.expiresAt!.isAfter(DateTime.now());

/// Read the signed-in member's live visit once per entry. This never starts a
/// scanner, requests permissions or writes a preference. A stale Home badge
/// by itself cannot authorize a table. The server rechecks the visit at join.
final _existingVisit = FutureProvider.autoDispose
    .family<
      PresenceSession?,
      ({Object key, String business, String? location})
    >((ref, scope) async {
      final auth = ref.watch(
        authProvider.select(
          (a) => (a.user?.id, a.isAuthenticated, a.sessionUnconfirmed),
        ),
      );
      final unlocked = ref.watch(
        moneyAccessProvider.select((a) => a.canViewMoney),
      );
      final gateway = ref.watch(presenceApiGatewayProvider);
      if (!unlocked ||
          auth.$1 == null ||
          !auth.$2 ||
          auth.$3 ||
          !gateway.isAvailable ||
          !AppConfig.presenceApiEnabled)
        return null;
      var active = true;
      ref.onDispose(() => active = false);
      try {
        final current = await gateway.fetchMe().timeout(
          const Duration(seconds: 3),
        );
        final session = current.session;
        if (!active ||
            !current.enabled ||
            session == null ||
            !eatPresenceMatches(session, scope.business, scope.location))
          return null;
        final status = await gateway.fetchStatus().timeout(
          const Duration(seconds: 3),
        );
        if (!active || !status.enabled) return null;
        final prefs = await gateway.fetchPreferences().timeout(
          const Duration(seconds: 3),
        );
        return active &&
                prefs.allowsDiscovery(status.consentVersion) &&
                eatPresenceMatches(session, scope.business, scope.location)
            ? session
            : null;
      } catch (_) {
        // A failed lookup leaves the regular consent and scan path available.
        return null;
      }
    });

/// A deliberate new scan is isolated from the Home discovery controller.
final _visitProvider = StateNotifierProvider.autoDispose
    .family<PresenceSessionController, PresenceSessionState, Object>((ref, _) {
      ref.watch(
        authProvider.select(
          (a) => (a.user?.id, a.isAuthenticated, a.sessionUnconfirmed),
        ),
      );
      ref.watch(moneyAccessProvider.select((access) => access.canViewMoney));
      return PresenceSessionController(ref, beaconOnly: true);
    });

class EatPresenceGate extends ConsumerStatefulWidget {
  const EatPresenceGate({
    super.key,
    required String this.businessId,
    this.resume = true,
    this.ink = const Color(0xff222959),
    required this.locationId,
    required this.onVerified,
  });

  /// A printed code contains only a token. The join endpoint must compare it
  /// to the detected session, including both business and branch.
  const EatPresenceGate.forTableCode({super.key, required this.onVerified})
    : resume = false,
      ink = const Color(0xff222959),
      businessId = null,
      locationId = null;

  final Color ink;
  final bool resume;
  final String? businessId;
  final String? locationId;
  final ValueChanged<PresenceSession> onVerified;

  @override
  ConsumerState<EatPresenceGate> createState() => _EatPresenceGateState();
}

class _EatPresenceGateState extends ConsumerState<EatPresenceGate> {
  Object _visit = Object();
  bool _saving = false;

  @override
  void didUpdateWidget(EatPresenceGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.businessId != oldWidget.businessId ||
        widget.locationId != oldWidget.locationId) {
      _visit = Object();
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.presenceApiEnabled ||
        !ref.watch(moneyAccessProvider.select((a) => a.canViewMoney)) ||
        !ref.watch(
          authProvider.select(
            (a) =>
                a.isAuthenticated &&
                !a.sessionUnconfirmed &&
                a.user?.id != null,
          ),
        )) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EatBeaconPlate(
            ink: widget.ink,
            running: false,
            tier: AzTier.still,
            label: "Unavailable",
            scan: null,
          ),
          const SizedBox(height: 16),
          const Text(
            'Table verification is unavailable. Please ask a waiter.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    final visit = _visit;
    final business = widget.businessId;
    if (widget.resume && business != null) {
      final existing = _existingVisit((
        key: visit,
        business: business,
        location: widget.locationId,
      ));
      ref.listen(existing, (_, next) {
        final session = next.asData?.value;
        if (session != null &&
            mounted &&
            visit == _visit &&
            (ModalRoute.of(context)?.isCurrent ?? true) &&
            eatPresenceMatches(session, business, widget.locationId)) {
          widget.onVerified(session);
        }
      });
      if (ref.watch(existing).isLoading) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Semantics(
            liveRegion: true,
            child: const Text('Checking your visit…'),
          ),
        );
      }
    }
    final provider = _visitProvider(visit);
    ref.listen(provider, (_, state) {
      if (state is PresenceSessionPlaced &&
          state.scannerSupported &&
          visit == _visit &&
          (ModalRoute.of(context)?.isCurrent ?? true) &&
          eatPresenceMatches(
            state.session,
            widget.businessId ?? state.session.businessId,
            widget.locationId,
          )) {
        widget.onVerified(state.session);
      }
    });
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final needsConsent = state is PresenceSessionNeedsConsent;
    final busy = _saving || state is PresenceSessionChecking;
    final message = switch (state) {
      PresenceSessionFailed(:final message) => message,
      PresenceSessionOff() =>
        'Table verification is unavailable. Please ask a waiter.',
      PresenceSessionWorking() => 'Use a customer account to join a table.',
      PresenceSessionPlaced(:final session) =>
        eatPresenceMatches(
              session,
              widget.businessId ?? session.businessId,
              widget.locationId,
            )
            ? 'Azaman Presence detected.'
            : 'We couldn’t confirm this branch. Check the restaurant and scan again.',
      PresenceSessionNotPlaced() =>
        'No matching device found. Move closer to the restaurant’s Presence device.',
      PresenceSessionNeedsConsent() =>
        'Turn on Nearby discovery to send nearby Bluetooth signals to Azaman for matching. This check won’t use GPS. You can turn discovery off in Settings.',
      PresenceSessionChecking() =>
        'Looking for the restaurant’s Bluetooth beacon…',
      _ => 'Scan the restaurant’s Azaman Presence device using Bluetooth.',
    };
    Future<void> scan() async {
      if (_saving || busy || visit != _visit) return;
      if (state is PresenceSessionNeedsConsent) {
        setState(() => _saving = true);
        try {
          await controller.giveConsent(
            shareWithVenue: state.current?.shareWithVenue ?? false,
          );
        } finally {
          if (mounted && visit == _visit) setState(() => _saving = false);
        }
      } else {
        await controller.rescan(requestBluetooth: true);
      }
    }

    final unavailable = state is PresenceSessionWorking;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 42),
            child: Center(child: Text(message, textAlign: TextAlign.center)),
          ),
        ),
        const SizedBox(height: 12),
        EatBeaconPlate(
          ink: widget.ink,
          tier: azTierOf(context, ref),
          running: busy,
          label: busy
              ? 'Scanning…'
              : needsConsent
              ? 'Turn on and scan'
              : unavailable
              ? 'Unavailable'
              : 'Scan',
          scan: busy || unavailable ? null : scan,
        ),
        if (needsConsent)
          TextButton(
            onPressed: busy ? null : controller.declineConsent,
            child: const Text('Not now'),
          ),
      ],
    );
  }
}
