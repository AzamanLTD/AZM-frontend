// =============================================================================
// AZAMAN — THE LINK THAT LETS A NEW PHONE IN
//
// azaman.tech/approve-phone#… comes by email when somebody signs in with email
// and PIN on a phone the account has not used. On the phone that asked, this
// page hands the code to the sign-in page and is not seen. Anywhere else it lets
// nobody in: it says where the link belongs, and what to do when it is not them.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/pin_sign_in.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ApprovePhoneScreen extends ConsumerStatefulWidget {
  const ApprovePhoneScreen({super.key});

  @override
  ConsumerState<ApprovePhoneScreen> createState() => _ApprovePhoneScreenState();
}

class _ApprovePhoneScreenState extends ConsumerState<ApprovePhoneScreen> {
  bool _looked = false;
  String? _code;

  @override
  void initState() {
    super.initState();
    newPhoneCode.addListener(_look);
    unawaited(_look());
  }

  @override
  void dispose() {
    newPhoneCode.removeListener(_look);
    super.dispose();
  }

  Future<void> _look() async {
    final code = newPhoneCode.value;
    // Taken out again below, which is no new link.
    if (code == null && _looked) return;
    final asked =
        !AuthGuard.isAuthenticated &&
        await ref.read(pinSignInProvider).waiting() != null;
    if (!mounted) return;
    if (asked) {
      // The sign-in page takes the code from here.
      context.go(AzRoutes.login);
      return;
    }
    // Never in the middle of a build: this may be the first look.
    await Future<void>.value();
    if (!mounted) return;
    setState(() {
      _looked = true;
      _code = code;
    });
    newPhoneCode.value = null;
  }

  void _leave() =>
      context.go(AuthGuard.isAuthenticated ? AzRoutes.shell : AzRoutes.login);

  @override
  Widget build(BuildContext context) => AzTwoToneFrame(
    title: 'New phone',
    plainChips: true,
    showBack: true,
    onBack: () => context.canPop() ? context.pop() : _leave(),
    doodles: DoodlePage.settings,
    upper: (context, tone) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 26),
      child: ExcludeSemantics(
        child: Center(
          child: Icon(
            HugeIconsStroke.smartPhone01,
            size: 56,
            color: tone.upper.textPrimary,
          ),
        ),
      ),
    ),
    lower: (context, tone) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: _looked ? _elsewhere(SettingsLook.of(tone)) : const SizedBox(),
        ),
      ),
    ),
  );

  Widget _elsewhere(SettingsLook look) {
    final code = _code;
    Widget says(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: look.groundInk, fontSize: 14.5, height: 1.45),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'This link belongs on the phone that is signing in',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (code == null)
          says('Open the link from the email there, or ask for a new one.')
        else ...[
          says('Open it there, or type this code on it:'),
          Text(
            '${code.substring(0, 4)} ${code.substring(4)}',
            key: const ValueKey('approve-phone-code'),
            textAlign: TextAlign.center,
            semanticsLabel: code.split('').join(' '),
            style: TextStyle(
              color: look.ink,
              fontSize: 34,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 14),
        ],
        says(
          'Never give the code to anyone, not even to us. If you are not '
          'signing in on another phone, someone knows your PIN: set a new one '
          'now.',
        ),
        SettingsButton(
          key: const ValueKey('approve-phone-new-pin'),
          look: look,
          solid: true,
          label: 'It is not me. Set a new PIN',
          onTap: () => context.push(AzRoutes.resetPin),
        ),
        const SizedBox(height: 8),
        SettingsButton(
          key: const ValueKey('approve-phone-leave'),
          look: look,
          label: AuthGuard.isAuthenticated ? 'Open Azaman' : 'Sign in',
          fill: Colors.transparent,
          ink: look.groundInk,
          onTap: _leave,
        ),
      ],
    );
  }
}
