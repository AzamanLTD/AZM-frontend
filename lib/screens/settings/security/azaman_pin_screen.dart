import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/widgets/security/pin_change_steps.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// What the screen knows about this account's unlock methods.
enum _UnlockCapsPhase { loading, known, unknown }

/// The Azaman PIN, and what this account can open its money with.
class AzamanPinScreen extends ConsumerStatefulWidget {
  const AzamanPinScreen({super.key});

  @override
  ConsumerState<AzamanPinScreen> createState() => _AzamanPinScreenState();
}

class _AzamanPinScreenState extends ConsumerState<AzamanPinScreen> {
  bool _pinSet = false;

  /// The steps were opened on a known answer. They stay where the person is
  /// while it is read again.
  bool _stepsOpen = false;

  /// The app-unlock capability read. Three states, because "we asked and could
  /// not find out" is not the same answer as "this account has nothing set up":
  /// showing an existing member as unconfigured is the bug this exists to stop.
  _UnlockCapsPhase _unlockCapsPhase = _UnlockCapsPhase.loading;
  AppUnlockCapabilities? _unlockCaps;

  /// Every read is stamped, so a slow answer for a previous account cannot
  /// paint itself over the current member's screen.
  int _unlockCapsGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadUnlockCapabilities();
  }

  /// Ask the server what this account can actually use to unlock money.
  ///
  /// The screen used to default every factor to "not configured" and never ask,
  /// so a member who HAD a PIN saw an unconfigured account. Availability is a
  /// server fact; this screen only reports what the server said.
  Future<void> _loadUnlockCapabilities() async {
    final generation = ++_unlockCapsGeneration;
    final userId = ref.read(currentUserProvider).value?.id;
    if (mounted) {
      setState(() => _unlockCapsPhase = _UnlockCapsPhase.loading);
    }
    try {
      final caps = await ref.read(appUnlockGatewayProvider).capabilities();
      if (!mounted || generation != _unlockCapsGeneration) return;
      // An answer for someone else is not shown; it is asked again for whoever
      // is signed in now.
      if (ref.read(currentUserProvider).value?.id != userId) {
        return await _loadUnlockCapabilities();
      }
      setState(() {
        _unlockCaps = caps;
        _unlockCapsPhase = _UnlockCapsPhase.known;
        // The server's answer is the only reason these may read as configured,
        // and it is also the only reason they may read as unconfigured: the
        // old `|| _pinSet` latch meant a PIN deleted elsewhere kept demanding a
        // current PIN here. A failed read never reaches this branch, it becomes
        // "unknown", so nothing is cleared on a guess.
        _pinSet = caps.pinConfigured;
        _stepsOpen = true;
      });
    } catch (_) {
      if (!mounted || generation != _unlockCapsGeneration) return;
      setState(() {
        _unlockCaps = null;
        _unlockCapsPhase = _UnlockCapsPhase.unknown;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Azaman PIN',
    scrollKey: const ValueKey('azaman-pin-scroll'),
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Whether this account has a PIN is a server fact. Until it arrives
        // the page may imply neither "no PIN" (a first-time pad over an
        // existing secret) nor "there is one".
        if (_stepsOpen)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: PinChangeSteps(
                tone: tone,
                hasPin: _pinSet,
                onStale: _loadUnlockCapabilities,
                onSaved: () {
                  setState(() => _pinSet = true);
                  ref.invalidate(unlockCapabilitiesProvider);
                  unawaited(_loadUnlockCapabilities());
                },
                onLeave: () => Navigator.of(context).maybePop(),
                onForgot: _unlockCaps?.forgotPin == null
                    ? null
                    : () => context.push(AzRoutes.resetPin),
                under: _about(tone, look),
              ),
            ),
          )
        else
          SettingsCard(
            tone: tone,
            dividers: false,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: _statusUnavailable(look),
              ),
            ],
          ),
        if (!_stepsOpen) _about(tone, look),
      ],
    ),
  );

  Widget _about(AzTwoTone tone, SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
      SettingsNote(
        'The PIN opens your money when your finger or face will not do. '
        'Azaman never asks for it to open the app or to sign in.',
        look: look,
      ),
      SettingsGroupTitle('What can open your money', look: look),
      _methods(tone, look),
    ],
  );

  /// The server has not said whether this account has a PIN. An empty first
  /// time form here would sit over a PIN that might already exist. This says
  /// what is known (nothing yet), offers the one thing that can change that,
  /// and shows no field the app would write.
  Widget _statusUnavailable(SettingsLook look) {
    final loading = _unlockCapsPhase == _UnlockCapsPhase.loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          loading ? 'Checking your PIN status…' : 'PIN status unavailable',
          key: const ValueKey('pin-status-unavailable'),
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: look.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          loading
              ? 'Azaman is asking the server what this account can use.'
              : 'Azaman could not confirm whether this account has a PIN, so '
                    'setting or changing one is unavailable right now. Nothing '
                    'has been changed.',
          style: TextStyle(fontSize: 13, height: 1.45, color: look.quietInk),
        ),
        if (!loading) ...[
          const SizedBox(height: 14),
          SettingsButton(
            key: const ValueKey('pin-status-retry'),
            look: look,
            label: 'Check again',
            onTap: _loadUnlockCapabilities,
          ),
        ],
      ],
    );
  }

  /// One truthful row for each way of unlocking. No row comes from a guess on
  /// the phone: it is the server's answer, or the card says there is none.
  Widget _methods(AzTwoTone tone, SettingsLook look) {
    if (_unlockCapsPhase == _UnlockCapsPhase.loading) {
      return SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            look: look,
            icon: SettingsDestination.moneyLock.icon,
            title: 'Checking what this account can use…',
            trailing: AzTurning(size: 18, color: look.quietInk),
          ),
        ],
      );
    }
    final caps = _unlockCaps;
    if (_unlockCapsPhase == _UnlockCapsPhase.unknown || caps == null) {
      return SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.alert02,
            title: "We could not confirm this account's unlock methods.",
            subtitle: 'That is not the same as having none set up.',
            trailing: SettingsButton(
              look: look,
              label: 'Retry',
              onTap: _loadUnlockCapabilities,
            ),
          ),
        ],
      );
    }
    String word(bool there) => there ? 'Configured' : 'Not configured';
    return SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          look: look,
          icon: SettingsDestination.pin.icon,
          title: 'Azaman PIN',
          subtitle: word(caps.pinConfigured),
        ),
        SettingsRow(
          look: look,
          icon: SettingsDestination.twoStep.icon,
          title: 'Authenticator app',
          subtitle: word(caps.authenticatorConfigured),
        ),
      ],
    );
  }
}
