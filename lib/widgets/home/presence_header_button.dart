// lib/widgets/home/presence_header_button.dart
// =============================================================================
// AZAMAN — HOME SONAR BUTTON (between the bell and the profile avatar)
//
// A round sonar button the member presses to check, right now, which place
// they are at: a customer sees "You're at <venue>" and what they can do there;
// staff whose store tickets are not showing press it to re-check, and their
// store's tickets, orders and shifts reload.
//
// Owner direction (8 Dec 2026): the button is ALWAYS shown to an unlocked
// member, "so people know what we are building". Two modes:
//   * LIVE — presence is on (client build gate, server flag, unlocked): a tap
//     opens the presence sheet and runs the real check.
//   * PREVIEW — presence is not live yet: a tap runs a short local sonar
//     sweep (no request, no Bluetooth, no location) and brings an honest
//     "coming soon" Nearby card to the front of the reminder deck.
// A locked app draws nothing presence-shaped above the lock surface.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/presence_session_controller.dart';
import 'package:azaman/providers/sonar_preview_provider.dart';
import 'package:azaman/screens/presence/presence_sheet.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';

class PresenceHeaderButton extends ConsumerStatefulWidget {
  const PresenceHeaderButton({super.key});

  /// Same box as the notification bell.
  static const double size = 40;

  @override
  ConsumerState<PresenceHeaderButton> createState() =>
      _PresenceHeaderButtonState();
}

class _PresenceHeaderButtonState extends ConsumerState<PresenceHeaderButton> {
  ProviderSubscription<bool>? _visibleSub;

  @override
  void initState() {
    super.initState();
    if (!AppConfig.presenceApiEnabled) return;
    // The first time presence becomes visible, read any open session (no
    // scan), so the button reflects it.
    _visibleSub = ref.listenManual<bool>(presenceVisibleProvider, (_, visible) {
      if (!visible) return;
      ref.read(presenceSessionControllerProvider.notifier).loadCurrent();
      _visibleSub?.close();
      _visibleSub = null;
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _visibleSub?.close();
    super.dispose();
  }

  void _onLiveTap() {
    AzamanHaptics.nav();
    showPresenceSheet(context);
  }

  void _onPreviewTap() {
    AzamanHaptics.nav();
    ref.read(sonarPreviewProvider.notifier).sweep();
    ref.read(reminderDeckFocusProvider.notifier).state = kNearbyPreviewCardId;
  }

  @override
  Widget build(BuildContext context) {
    // Nothing presence-shaped above the lock surface.
    if (ref.watch(moneyAccessProvider).isLocked) return const SizedBox.shrink();

    final colors = homeColors(context, ref);
    final live =
        AppConfig.presenceApiEnabled && ref.watch(presenceVisibleProvider);

    if (!live) {
      final preview = ref.watch(sonarPreviewProvider);
      return _SonarButton(
        tapKey: const ValueKey('home-sonar-preview'),
        label: preview.scanning
            ? 'Scanning for stores near you'
            : 'Scan for stores near you',
        scanning: preview.scanning,
        found: false,
        accent: colors.accent,
        ink: colors.textPrimary,
        onTap: _onPreviewTap,
      );
    }

    final state = ref.watch(presenceSessionControllerProvider);
    final venue = switch (state) {
      PresenceSessionPlaced(:final session) => session.venueName,
      PresenceSessionWorking(:final session) => session.venueName,
      _ => null,
    };
    final here = venue != null;

    return _SonarButton(
      tapKey: const ValueKey('home-presence-button'),
      label: here ? 'Presence: at $venue' : 'Check where I am',
      scanning: state is PresenceSessionChecking,
      found: here,
      accent: colors.accent,
      ink: colors.textPrimary,
      onTap: _onLiveTap,
    );
  }
}

/// The round sonar face: a soft accent disc with a radar glyph; while
/// [scanning], two rings ripple outward from it like a sonar ping. With
/// reduced motion the rings are replaced by one still ring.
class _SonarButton extends StatefulWidget {
  /// On the tappable box itself (the bell's size), not the padded slot.
  final Key tapKey;
  final String label;
  final bool scanning;
  final bool found;
  final Color accent;
  final Color ink;
  final VoidCallback onTap;

  const _SonarButton({
    required this.tapKey,
    required this.label,
    required this.scanning,
    required this.found,
    required this.accent,
    required this.ink,
    required this.onTap,
  });

  @override
  State<_SonarButton> createState() => _SonarButtonState();
}

class _SonarButtonState extends State<_SonarButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ping = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  void _sync(bool travel) {
    final run = widget.scanning && travel;
    if (run && !_ping.isAnimating) {
      _ping.repeat();
    } else if (!run && _ping.isAnimating) {
      _ping
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _ping.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final travel = AzMotion.of(context).travel;
    _sync(travel);
    final accent = widget.accent;
    const size = PresenceHeaderButton.size;

    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Semantics(
        button: true,
        label: widget.label,
        child: GestureDetector(
          key: widget.tapKey,
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: AnimatedBuilder(
              animation: _ping,
              builder: (context, child) => CustomPaint(
                painter: _SonarPainter(
                  accent: accent,
                  t: _ping.value,
                  rippling: widget.scanning && travel,
                  stillRing: widget.scanning && !travel,
                ),
                child: child,
              ),
              child: Center(
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: widget.found ? 0.28 : 0.16),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.55),
                      width: 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    widget.found || widget.scanning
                        ? HugeIconsSolid.radar03
                        : HugeIconsStroke.radar03,
                    size: 19,
                    color: widget.ink,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SonarPainter extends CustomPainter {
  final Color accent;
  final double t;
  final bool rippling;
  final bool stillRing;

  const _SonarPainter({
    required this.accent,
    required this.t,
    required this.rippling,
    required this.stillRing,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const inner = 17.0;
    final outer = size.shortestSide / 2 + 6;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    if (stillRing) {
      paint.color = accent.withValues(alpha: 0.45);
      canvas.drawCircle(c, inner + 4, paint);
      return;
    }
    if (!rippling) return;
    for (final phase in const [0.0, 0.5]) {
      final p = (t + phase) % 1.0;
      paint.color = accent.withValues(alpha: (1 - p) * 0.6);
      canvas.drawCircle(c, inner + (outer - inner) * p, paint);
    }
  }

  @override
  bool shouldRepaint(_SonarPainter old) =>
      old.t != t ||
      old.rippling != rippling ||
      old.stillRing != stillRing ||
      old.accent != accent;
}
