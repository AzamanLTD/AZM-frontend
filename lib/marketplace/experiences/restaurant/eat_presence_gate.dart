import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/presence_session_controller.dart';
import 'package:azaman/services/presence/presence_session.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_logo_mark.dart';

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

/// Each visit gets a fresh check. Never reuse a Home or a previous table scan.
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
    required this.locationId,
    required this.onVerified,
  });

  /// A printed code contains only a token. The join endpoint must compare it
  /// to the detected session, including both business and branch.
  const EatPresenceGate.forTableCode({super.key, required this.onVerified})
    : businessId = null,
      locationId = null;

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
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ScanMark(running: false, tier: AzTier.still),
          SizedBox(height: 16),
          Text(
            'Table verification is unavailable. Please ask a waiter.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    final visit = _visit;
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
      PresenceSessionChecking() => 'Checking this restaurant…',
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

    final surface = Theme.of(context).colorScheme.primary;
    final ink = surface.computeLuminance() > .18 ? Colors.black : Colors.white;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(message, textAlign: TextAlign.center),
        ),
        const SizedBox(height: 12),
        FilledButton(
          key: const ValueKey('eat_presence_scan'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(120, 120),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(38),
            ),
            padding: const EdgeInsets.all(16),
            backgroundColor: surface,
            foregroundColor: ink,
            disabledBackgroundColor: surface,
            disabledForegroundColor: ink,
          ),
          onPressed: busy ? null : scan,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DefaultTextStyle.merge(
                style: TextStyle(color: ink),
                child: _ScanMark(running: busy, tier: azTierOf(context, ref)),
              ),
              const SizedBox(height: 8),
              Text(
                busy
                    ? 'Checking…'
                    : needsConsent
                    ? 'Turn on and scan'
                    : 'Scan',
                style: TextStyle(color: ink, fontWeight: FontWeight.w700),
              ),
            ],
          ),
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

class _ScanMark extends StatefulWidget {
  const _ScanMark({required this.running, required this.tier});

  final bool running;
  final AzTier tier;

  @override
  State<_ScanMark> createState() => _ScanMarkState();
}

class _ScanMarkState extends State<_ScanMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  );

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink =
        DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onPrimary;
    final animate = widget.running && widget.tier != AzTier.still;
    if (animate && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!animate && _pulse.isAnimating) {
      _pulse.stop();
    }
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, _) {
        final value = animate ? Curves.easeInOut.transform(_pulse.value) : 1.0;
        return AzLogoMark(
          size: const Size.square(48),
          outlineColor: ink,
          fillColor: ink,
          fill1: value,
          fill2: widget.tier == AzTier.full
              ? (value * 1.5).clamp(0.0, 1.0)
              : value,
          fill3: widget.tier == AzTier.full
              ? (value * 2).clamp(0.0, 1.0)
              : value,
        );
      },
    );
  }
}
