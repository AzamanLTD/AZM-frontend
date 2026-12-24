// =============================================================================
// SECURITY
//
// The upper tone says how well the account is kept and what is still missing.
// Below: how the person signs in, what locks on this phone, and where else the
// account is open. Two-step sign-in and the Azaman PIN have pages of their own.
//
// Nothing here moves before it is true: a value that is not known reads "—", a
// list that did not load says so, and a device is gone once the server says it
// is. Pieces: lib/screens/settings/security/.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/security/unfinished_payments.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_lock.dart';
import 'package:azaman/services/known_phone.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/security/app_lock_page.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

export 'package:azaman/screens/settings/data_copy_screen.dart'
    show dataCopyCounts;
export 'package:azaman/screens/settings/security/security_facts.dart'
    show securityApiClientProvider;

class SecuritySettingsScreen extends ConsumerStatefulWidget {
  const SecuritySettingsScreen({super.key, this.openAt});

  /// The part to bring into view, for a search result or an old link:
  /// [SettingsDestination.devices], [SettingsDestination.appLock] or
  /// [SettingsDestination.biometrics].
  final SettingsDestination? openAt;

  @override
  ConsumerState<SecuritySettingsScreen> createState() =>
      _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState
    extends ConsumerState<SecuritySettingsScreen> {
  final _phoneKey = GlobalKey();
  final _devicesKey = GlobalKey();
  bool _broughtIntoView = false;

  bool _lockSaving = false;
  String? _lockProblem;
  bool _fingerSaving = false;
  String? _fingerProblem;

  /// The device being signed out, or [_everyone].
  String? _signingOut;
  static const _everyone = 'everyone';
  String? _devicesProblem;

  void _bringIntoView() {
    final key = switch (widget.openAt) {
      SettingsDestination.devices => _devicesKey,
      SettingsDestination.appLock ||
      SettingsDestination.biometrics => _phoneKey,
      _ => null,
    };
    if (key == null || _broughtIntoView) return;
    _broughtIntoView = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final there = key.currentContext;
      if (there == null || !mounted) return;
      Scrollable.ensureVisible(there, alignment: 0.1);
    });
  }

  Future<void> _reload() async {
    ref
      ..invalidate(signInMethodsProvider)
      ..invalidate(unlockCapabilitiesProvider)
      ..invalidate(backupCodesLeftProvider)
      ..invalidate(signedInDevicesProvider)
      ..invalidate(fingerprintChoiceProvider);
    try {
      await Future.wait<Object?>([
        ref.read(signInMethodsProvider.future),
        ref.read(unlockCapabilitiesProvider.future),
        ref.read(backupCodesLeftProvider.future),
        ref.read(signedInDevicesProvider.future),
      ]);
    } catch (_) {
      // Each part of the page says so itself.
    }
  }

  // ── On this phone ──────────────────────────────────────────────────────────

  Future<void> _setLock(bool on) async {
    setState(() {
      _lockSaving = true;
      _lockProblem = null;
    });
    // Both ways need proof: a lock nobody here can open must not go on, and
    // someone holding an open phone must not be able to take it off.
    final proved = await askIfItIsYou(
      context,
      title: on ? 'Lock Azaman' : 'Stop locking Azaman',
      reason: on ? 'Lock Azaman on this phone' : 'Stop locking Azaman',
    );
    var kept = false;
    if (proved) kept = await ref.read(appLockProvider).setOn(on);
    if (!mounted) return;
    setState(() {
      _lockSaving = false;
      if (proved && !kept) {
        _lockProblem =
            'Not saved. It is still ${on ? 'off' : 'on'}: this phone did not '
            'keep the change.';
      }
    });
  }

  Future<void> _pickWait() async {
    final lock = ref.read(appLockProvider);
    final picked = await AzamanSheet.showWhisper<Duration>(
      context,
      builder: (sheet) => _WaitChoices(chosen: lock.wait),
    );
    if (picked == null || picked == lock.wait) return;
    final kept = await lock.setWait(picked);
    if (!mounted) return;
    setState(
      () => _lockProblem = kept
          ? null
          : 'Not saved. It still locks after '
                '${appLockWaitWords(lock.wait).toLowerCase()}.',
    );
  }

  Future<void> _setFinger(bool on) async {
    setState(() {
      _fingerSaving = true;
      _fingerProblem = null;
    });
    final phone = ref.read(phoneLockProvider);
    String? problem;
    try {
      final proved = await phone.ask(
        on
            ? 'Use your fingerprint or face in Azaman'
            : 'Stop using your fingerprint or face in Azaman',
      );
      if (proved) {
        await phone.allow(on);
      } else {
        problem =
            'Your phone did not confirm it was you. It is still '
            '${on ? 'off' : 'on'}.';
      }
    } catch (_) {
      problem = 'Not saved. It is still ${on ? 'off' : 'on'}.';
    }
    if (!mounted) return;
    ref.invalidate(fingerprintChoiceProvider);
    setState(() {
      _fingerSaving = false;
      _fingerProblem = problem;
    });
  }

  // ── Where you are signed in ────────────────────────────────────────────────

  Future<void> _signOut(SignedInDevice device, {required bool known}) async {
    final sure = await AzamanConfirmSheet.show(
      context,
      title: 'Sign out ${device.name}?',
      message: known
          ? 'It is signed out at once. Whoever uses it has to sign in again.'
          : 'We could not tell which of these is this phone. If this is it, '
                'you have to sign in again here.',
      confirmLabel: 'Sign it out',
      destructive: true,
      icon: HugeIconsStroke.logout01,
    );
    if (sure != true || !mounted) return;
    await _change(
      device.id,
      () => ref
          .read(securityApiClientProvider)
          .post('/security/sessions/${device.id}/revoke', {}),
      done: '${device.name} is signed out',
    );
  }

  Future<void> _signOutOthers() async {
    final sure = await AzamanConfirmSheet.show(
      context,
      title: 'Sign out everywhere else?',
      message:
          'Every other device is signed out at once. This phone stays signed '
          'in.',
      confirmLabel: 'Sign them out',
      destructive: true,
      icon: HugeIconsStroke.logout01,
    );
    if (sure != true || !mounted) return;
    await _change(
      _everyone,
      () => ref
          .read(securityApiClientProvider)
          .post('/security/sessions/revoke-others', {}),
      done: 'Your other devices are signed out',
    );
  }

  /// For a server that cannot tell which device is asking: this one goes too.
  Future<void> _signOutEverywhere() async {
    final sure = await AzamanConfirmSheet.show(
      context,
      title: 'Sign out everywhere?',
      message:
          'Every device is signed out, and this phone too. You sign in again '
          'to come back.',
      confirmLabel: 'Sign out everywhere',
      destructive: true,
      icon: HugeIconsStroke.logout01,
    );
    if (sure != true || !mounted) return;
    final out = await _change(
      _everyone,
      () => ref
          .read(securityApiClientProvider)
          .post('/security/sessions/revoke-all', {}),
      reload: false,
    );
    if (!out || !mounted) return;
    // The server forgot this phone too: its PIN signs nobody in now.
    unawaited(ref.read(knownPhonesProvider).forget());
    try {
      await ref.read(authProvider).logout();
    } catch (e) {
      debugPrint('[Security] leaving after sign out everywhere: $e');
    }
    if (mounted) context.go(AzRoutes.login);
  }

  Future<bool> _change(
    String who,
    Future<Object?> Function() send, {
    String? done,
    bool reload = true,
  }) async {
    setState(() {
      _signingOut = who;
      _devicesProblem = null;
    });
    String? problem;
    try {
      await send();
    } on ApiException catch (e) {
      // Gone already is what was asked for.
      if (e.statusCode != 404 || who == _everyone) {
        problem = 'Nobody was signed out. ${plainError(e)}';
      }
    } catch (e) {
      // The answer was lost, so what happened is not known: the list is read
      // again and shows it.
      problem = 'We could not confirm that. ${plainError(e)}';
    }
    if (!mounted) return problem == null;
    if (reload || problem != null) {
      ref.invalidate(signedInDevicesProvider);
      try {
        await ref.read(signedInDevicesProvider.future);
      } catch (_) {
        // The list says so itself.
      }
      if (!mounted) return problem == null;
    }
    setState(() {
      _signingOut = null;
      _devicesProblem = problem;
    });
    if (problem == null && done != null) {
      AzamanHaptics.confirm();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(done), behavior: SnackBarBehavior.floating),
      );
    }
    return problem == null;
  }

  // ── The page ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // Signed-in devices sit low on the page and move as it fills, so wait for
    // them before bringing them into view.
    if (widget.openAt != SettingsDestination.devices ||
        !ref.watch(signedInDevicesProvider).isLoading) {
      _bringIntoView();
    }
    return SettingsPage(
      title: 'Security',
      scrollKey: const ValueKey('security-scroll'),
      onRefresh: _reload,
      upper: (context, tone, look) => _ProtectionsBar(
        protections: ref.watch(protectionsProvider),
        tone: tone,
      ),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroupTitle('Signing in', look: look),
          SettingsCard(tone: tone, children: _signingIn(look)),
          KeyedSubtree(
            key: _phoneKey,
            child: SettingsGroupTitle('On this phone', look: look),
          ),
          SettingsCard(tone: tone, children: _onThisPhone(tone, look)),
          UnfinishedPayments(tone: tone),
          KeyedSubtree(
            key: _devicesKey,
            child: SettingsGroupTitle('Where you are signed in', look: look),
          ),
          ..._devices(tone, look),
          const SizedBox(height: 12),
          SettingsCard(
            tone: tone,
            children: [_row(look, SettingsDestination.activity)],
          ),
        ],
      ),
    );
  }

  Widget _row(
    SettingsLook look,
    SettingsDestination d, {
    String? value,
    Widget? trailing,
  }) => SettingsRow(
    look: look,
    icon: d.icon,
    title: d.title,
    subtitle: d == SettingsDestination.password ? null : d.subtitle,
    value: value,
    trailing: trailing,
    onTap: () => d.open(context),
  );

  /// A value from an answer: nothing while it is asked, a dash when it could
  /// not be had.
  String? _word<T>(AsyncValue<T> answer, String? Function(T) say) =>
      answer.hasValue
      ? say(answer.requireValue)
      : answer.hasError
      ? '—'
      : null;

  List<Widget> _signingIn(SettingsLook look) {
    final methods = ref.watch(signInMethodsProvider);
    final caps = ref.watch(unlockCapabilitiesProvider);
    final codes = ref.watch(backupCodesLeftProvider).valueOrNull;
    final how = methods.valueOrNull;
    final linked = [
      if (how?.google ?? false) ('Google', HugeIconsStroke.google),
      if (how?.apple ?? false) ('Apple', HugeIconsStroke.apple),
    ];
    // An account with an authenticator and no password keeps signing in with
    // its provider, so there is no page to open.
    final noPassword = how != null && !how.hasPassword && !how.canSetPassword;
    return [
      if (noPassword)
        SettingsRow(
          look: look,
          icon: SettingsDestination.password.icon,
          title: 'Password',
          subtitle: linked.isEmpty
              ? null
              : 'You sign in with ${linked.map((l) => l.$1).join(' or ')}',
          value: 'Not set',
        )
      else
        _row(
          look,
          SettingsDestination.password,
          value: _word(
            methods,
            (m) => m.assumed
                ? null
                : m.hasPassword
                ? 'Set'
                : 'Not set',
          ),
        ),
      for (final (name, icon) in linked)
        SettingsRow(look: look, icon: icon, title: name, value: 'Linked'),
      _row(
        look,
        SettingsDestination.twoStep,
        value: _word(caps, (c) => c.authenticatorConfigured ? 'On' : 'Off'),
      ),
      if (codes != null && codes.offered && codes.authenticatorOn)
        _row(
          look,
          SettingsDestination.backupCodes,
          value: codes.left == 0 ? null : '${codes.left} left',
          trailing: codes.left == 0 ? _Flag('Not saved', look: look) : null,
        ),
    ];
  }

  List<Widget> _onThisPhone(AzTwoTone tone, SettingsLook look) {
    final lock = ref.watch(appLockProvider);
    final finger = ref.watch(fingerprintChoiceProvider).valueOrNull;
    final caps = ref.watch(unlockCapabilitiesProvider);
    return [
      SettingsSwitchRow(
        key: const ValueKey('app-lock-switch'),
        look: look,
        tone: tone,
        icon: SettingsDestination.appLock.icon,
        title: SettingsDestination.appLock.title,
        subtitle: SettingsDestination.appLock.subtitle,
        value: lock.on,
        saving: _lockSaving,
        problem: _lockProblem,
        onChanged: _setLock,
      ),
      if (lock.on)
        SettingsRow(
          key: const ValueKey('app-lock-wait'),
          look: look,
          icon: HugeIconsStroke.clock01,
          title: 'Lock after',
          value: appLockWaitWords(lock.wait),
          onTap: _pickWait,
        ),
      SettingsSwitchRow(
        key: const ValueKey('fingerprint-switch'),
        look: look,
        tone: tone,
        icon: SettingsDestination.biometrics.icon,
        title: SettingsDestination.biometrics.title,
        subtitle: finger != null && !finger.possible
            ? 'Add a fingerprint or face in your phone’s settings first'
            : SettingsDestination.biometrics.subtitle,
        value: finger?.allowed,
        saving: _fingerSaving,
        problem: _fingerProblem,
        // One that was on before can still be turned off.
        onChanged: finger != null && (finger.possible || finger.allowed)
            ? _setFinger
            : null,
      ),
      _row(
        look,
        SettingsDestination.pin,
        value: _word(caps, (c) => c.pinConfigured ? 'Set' : 'Not set'),
      ),
    ];
  }

  List<Widget> _devices(AzTwoTone tone, SettingsLook look) {
    final answer = ref.watch(signedInDevicesProvider);
    final devices = answer.valueOrNull;
    if (devices == null) {
      if (answer.hasError) {
        return [
          SettingsProblem(
            tone: tone,
            text: plainError(answer.error, fallback: 'Try again.'),
            onRetry: () => ref.invalidate(signedInDevicesProvider),
          ),
        ];
      }
      return [
        SettingsCard(
          tone: tone,
          children: [
            SettingsRow(
              look: look,
              icon: SettingsDestination.devices.icon,
              title: 'Looking for your devices…',
            ),
          ],
        ),
      ];
    }
    final known = devices.any((d) => d.isThisPhone);
    final busy = _signingOut != null;
    return [
      SettingsCard(
        tone: tone,
        children: [
          if (devices.isEmpty)
            SettingsRow(
              look: look,
              icon: SettingsDestination.devices.icon,
              title: 'No devices to show',
            ),
          for (final d in devices)
            SettingsRow(
              look: look,
              icon: d.isComputer
                  ? HugeIconsStroke.laptop
                  : HugeIconsStroke.smartPhone01,
              title: d.name,
              subtitle: d.isThisPhone
                  ? 'Active now'
                  : lastSeenWords(d.lastSeen),
              value: d.isThisPhone ? 'This phone' : null,
              trailing: d.isThisPhone
                  ? null
                  : SettingsButton(
                      key: ValueKey('sign-out-${d.id}'),
                      look: look,
                      label: 'Sign out',
                      busy: _signingOut == d.id,
                      onTap: busy ? null : () => _signOut(d, known: known),
                    ),
            ),
          if (known && devices.length > 1)
            SettingsRow(
              key: const ValueKey('sign-out-others'),
              look: look,
              icon: HugeIconsStroke.logout01,
              title: 'Sign out everywhere else',
              subtitle: _signingOut == _everyone
                  ? 'Signing them out…'
                  : 'This phone stays signed in',
              danger: true,
              onTap: busy ? null : _signOutOthers,
            ),
          if (!known && devices.isNotEmpty)
            SettingsRow(
              key: const ValueKey('sign-out-everywhere'),
              look: look,
              icon: HugeIconsStroke.logout01,
              title: 'Sign out everywhere',
              subtitle: _signingOut == _everyone
                  ? 'Signing out…'
                  : 'This phone too. You sign in again',
              danger: true,
              onTap: busy ? null : _signOutEverywhere,
            ),
        ],
      ),
      if (_devicesProblem != null)
        Semantics(
          liveRegion: true,
          child: SettingsNote(_devicesProblem!, look: look),
        )
      else if (!known && devices.length > 1)
        SettingsNote(
          'We could not tell which of these is this phone.',
          look: look,
        ),
    ];
  }
}

/// A short word on the strong colour, for the one thing that needs doing.
class _Flag extends StatelessWidget {
  const _Flag(this.text, {required this.look});

  final String text;
  final SettingsLook look;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: ShapeDecoration(
          color: look.solid,
          shape: settingsShape(12),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: look.onSolid,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Icon(HugeIconsStroke.arrowRight01, color: look.quietInk, size: 16),
    ],
  );
}

class _ProtectionsBar extends StatelessWidget {
  const _ProtectionsBar({required this.protections, required this.tone});

  final Protections protections;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    final quiet = readableInk(tone.upper.textSecondary, tone.upperFill);
    final parts = protections.parts;
    String state(Protection p) => switch (p.on) {
      true => 'On',
      false => 'Not yet',
      null => protections.checking ? 'Checking' : '—',
    };
    Widget bar(Protection p) => Container(
      height: 7,
      decoration: ShapeDecoration(
        color: p.on == true ? ink : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(color: p.on == true ? ink : quiet, width: 1.4),
        ),
      ),
    );
    Widget words(Protection p, {required bool beside}) => Text.rich(
      TextSpan(
        text: p.label,
        children: [
          if (beside || p.on != true)
            TextSpan(
              text: '${beside ? ': ' : '\n'}${state(p)}',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
        ],
      ),
      style: TextStyle(
        color: ink,
        fontSize: 12.5,
        height: 1.35,
        fontWeight: FontWeight.w600,
      ),
    );
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            protections.headline,
            style: TextStyle(
              color: ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            protections.next,
            style: TextStyle(color: quiet, fontSize: 13.5, height: 1.4),
          ),
          const SizedBox(height: 14),
          // Four words side by side do not fit once the text is large.
          if (settingsStacks(context))
            for (final p in parts)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bar(p),
                    const SizedBox(height: 6),
                    words(p, beside: true),
                  ],
                ),
              )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, p) in parts.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        bar(p),
                        const SizedBox(height: 7),
                        words(p, beside: false),
                      ],
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _WaitChoices extends ConsumerWidget {
  const _WaitChoices({required this.chosen});

  final Duration chosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(themeProvider).colors.textPrimary;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final wait in kAppLockWaits)
            Material(
              type: MaterialType.transparency,
              child: Semantics(
                inMutuallyExclusiveGroup: true,
                checked: wait == chosen,
                child: ListTile(
                  minTileHeight: 52,
                  onTap: () => Navigator.pop(context, wait),
                  title: Text(
                    appLockWaitWords(wait),
                    style: TextStyle(color: text),
                  ),
                  trailing: wait == chosen
                      ? Icon(HugeIconsStroke.tick02, color: text)
                      : null,
                ),
              ),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
