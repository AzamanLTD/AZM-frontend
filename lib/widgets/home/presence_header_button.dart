// lib/widgets/home/presence_header_button.dart
// =============================================================================
// AZAMAN — HOME PRESENCE BUTTON (between the bell and the profile avatar)
//
// A small button the member presses to check, right now, which place they
// are at: a customer sees "You're at <venue>" and what they can do there;
// staff whose store tickets are not showing press it to re-check, and their
// store's tickets, orders and shifts reload.
//
// It is drawn ONLY while presence is on: the client build gate, the server
// flag (GET /presence/status) and an unlocked app. Otherwise it is a
// zero-size box, so the header lays out exactly as it did before.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/presence_session_controller.dart';
import 'package:azaman/screens/presence/presence_sheet.dart';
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

  void _onTap() {
    AzamanHaptics.nav();
    showPresenceSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    // Build gate off: nothing is read, nothing is requested, nothing drawn.
    if (!AppConfig.presenceApiEnabled) return const SizedBox.shrink();
    if (!ref.watch(presenceVisibleProvider)) return const SizedBox.shrink();

    final colors = homeColors(context, ref);
    final state = ref.watch(presenceSessionControllerProvider);
    final venue = switch (state) {
      PresenceSessionPlaced(:final session) => session.venueName,
      PresenceSessionWorking(:final session) => session.venueName,
      _ => null,
    };
    final here = venue != null;

    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Semantics(
        button: true,
        label: here ? 'Presence: at $venue' : 'Check where I am',
        child: GestureDetector(
          key: const ValueKey('home-presence-button'),
          behavior: HitTestBehavior.opaque,
          onTap: _onTap,
          child: SizedBox(
            width: PresenceHeaderButton.size,
            height: PresenceHeaderButton.size,
            child: Center(
              child: Icon(
                here ? HugeIconsSolid.radar03 : HugeIconsStroke.radar03,
                size: 22,
                color: here ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
