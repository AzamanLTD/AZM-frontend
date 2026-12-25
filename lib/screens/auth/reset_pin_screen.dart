// =============================================================================
// AZAMAN — A NEW PIN FROM THE LINK
//
// The page a PIN link from an email opens (azaman.tech/reset-pin#…). Open to
// everyone, signed in or not: the link is the proof. It signs nobody in.
//
// When the app itself is locked, the lock in front of it takes the link and does
// this there (app_lock_page.dart), and this page leaves.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;

import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/app_lock.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/security/pin_reset_steps.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ResetPinScreen extends ConsumerStatefulWidget {
  const ResetPinScreen({super.key});

  @override
  ConsumerState<ResetPinScreen> createState() => _ResetPinScreenState();
}

class _ResetPinScreenState extends ConsumerState<ResetPinScreen> {
  String? _secret;
  bool _done = false;

  /// The lock took the link that opened this page.
  bool _behindLock = false;

  @override
  void initState() {
    super.initState();
    pinResetSecret.addListener(_take);
    _take();
  }

  @override
  void dispose() {
    pinResetSecret.removeListener(_take);
    super.dispose();
  }

  void _take() {
    final secret = pinResetSecret.value;
    if (secret == null) return;
    if (ref.read(appLockProvider).covers) {
      _behindLock = true;
      return;
    }
    _secret = secret;
    _done = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (pinResetSecret.value == secret) pinResetSecret.value = null;
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _leave() =>
      context.go(AuthGuard.isAuthenticated ? AzRoutes.shell : AzRoutes.login);

  @override
  Widget build(BuildContext context) {
    ref.listen(appLockProvider, (_, lock) {
      if (!_behindLock || lock.covers) return;
      _behindLock = false;
      // Opened another way, with the link still waiting: go on with it here.
      if (pinResetSecret.value != null) {
        _take();
      } else {
        _leave();
      }
    });
    return AzTwoToneFrame(
      title: _done ? 'New PIN' : 'Azaman PIN',
      plainChips: true,
      showBack: true,
      onBack: () => context.canPop() ? context.pop() : _leave(),
      doodles: DoodlePage.settings,
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 26),
        child: ExcludeSemantics(
          child: Center(
            child: AzLogoMark(
              size: const Size(72, 70),
              outlineColor: tone.upper.textPrimary,
              fillColor: tone.upper.textPrimary,
              fill1: 1,
              fill2: 1,
              fill3: 1,
            ),
          ),
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _done
                ? _finished(tone)
                : PinResetSteps(
                    tone: tone,
                    linkSecret: _secret,
                    // Google and Apple prove whoever is signed in.
                    emailOnly: !AuthGuard.isAuthenticated,
                    onDone: (_) => setState(() => _done = true),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _finished(AzTwoTone tone) {
    final look = SettingsLook.of(tone);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            'Your new PIN is set.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 18),
        SettingsButton(
          key: const ValueKey('reset-pin-leave'),
          look: look,
          solid: true,
          label: AuthGuard.isAuthenticated ? 'Open Azaman' : 'Sign in',
          onTap: _leave,
        ),
      ],
    );
  }
}
