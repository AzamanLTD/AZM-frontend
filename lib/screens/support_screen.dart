// =============================================================================
// HELP — write to a person, a few quick answers, and what the app is.
//
//   • every answer describes something the app does today; an answer about a
//     feature that waits is not shown while it waits;
//   • two real ways to reach us: a message in the app, where the server has
//     the support desk, and the support address (utils/support_contact). No
//     answer time is promised, because none is set;
//   • "Report a problem" starts an email the person can read before sending.
// =============================================================================

import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/providers/app_version_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/screens/support/support_parts.dart';
import 'package:azaman/services/support_service.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:azaman/utils/problem_report.dart';

typedef _Answer = ({IconData icon, String question, String answer});

/// Also shown to somebody who is not signed in.
const _signIn = <_Answer>[
  (
    icon: HugeIconsStroke.key01,
    question: 'I cannot sign in',
    answer:
        'Continue with the same Google or Apple account you joined with. If '
        'you no longer have it, write to us and tell us your username or '
        'your Azaman number.',
  ),
  (
    icon: HugeIconsStroke.smartPhone01,
    question: 'I lost my phone',
    answer:
        'Sign in on another phone with the same Google or Apple account. Then '
        'open Security in Settings, choose Signed-in devices and sign the '
        'lost phone out. Ask your network to block your SIM as well. If you '
        'cannot sign in, write to us.',
  ),
];

const _everyday = <_Answer>[
  (
    icon: HugeIconsStroke.deliveryBox01,
    question: 'Something is wrong with my order',
    answer:
        'Open Orders from the top of Marketplace and choose the order to see '
        'where it is. If that does not settle it, write to us with the name '
        'of the store and the day you ordered.',
  ),
  ..._signIn,
  (
    icon: HugeIconsStroke.userIdVerification,
    question: 'My identity check failed',
    answer:
        'Open Your account in Settings, then Identity check. It shows the '
        'reason when there is one, and you can try again from there. The '
        'check confirms your identity and nothing else.',
  ),
  (
    icon: HugeIconsStroke.userBlock01,
    question: 'Someone is bothering me',
    answer:
        'Open their profile or your chat with them, then the menu at the top, '
        'and choose Block or Report. They are not told. Everyone you have '
        'blocked is under Privacy in Settings.',
  ),
];

/// About features that wait at launch: shown only once they are open.
const _money = <_Answer>[
  (
    icon: HugeIconsStroke.moneyReceive01,
    question: 'How do deposits work?',
    answer:
        'Add a MoMo number under Accounts, then start a deposit. Azaman sends '
        'an STK push to that number; approve it on your phone and the money '
        'reaches your balance once it is confirmed.',
  ),
  (
    icon: HugeIconsStroke.moneySend01,
    question: 'Where do withdrawals arrive?',
    answer:
        'At a saved payout destination. You add and check your own under '
        'Accounts in Settings.',
  ),
  (
    icon: HugeIconsStroke.identityCard,
    question: 'What is my AZM ID?',
    answer:
        'It is your public Azaman number, like AZM-000123456. People can use '
        'it to find your profile and send to you. It never reveals your '
        'balance.',
  ),
  (
    icon: HugeIconsStroke.lockKey,
    question: 'How do I protect my account?',
    answer:
        'Turn on the biometric lock under Security so payments ask for your '
        'fingerprint or face, and keep two-step sign-in on. Recent sign-ins '
        'are there too.',
  ),
];

class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key, this.inApp = false, this.signedOut = false});

  /// Opened from the sign-in page: only what helps somebody get in.
  final bool signedOut;

  /// Asks the server whether people can write to Azaman in the app. Until it
  /// says yes, only the email address is offered.
  final bool inApp;

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  /// The person's conversations with Azaman, or null while the server has not
  /// said that it takes messages.
  SupportList? _desk;
  StreamSubscription<String>? _news;

  @override
  void initState() {
    super.initState();
    if (!widget.inApp) return;
    _news = ref.read(supportNewsProvider).listen((_) => _ask());
    _ask();
  }

  @override
  void dispose() {
    _news?.cancel();
    super.dispose();
  }

  Future<void> _ask() async {
    try {
      final desk = await ref.read(supportServiceProvider).list();
      if (mounted) setState(() => _desk = desk);
    } catch (e) {
      // The address is still there, and so is what was already shown.
      debugPrint('[Support] could not be asked: ${e.runtimeType}');
    }
  }

  Future<void> _go(Future<void> Function() page) async {
    AzamanHaptics.nav();
    await page();
    if (mounted) await _ask();
  }

  @override
  Widget build(BuildContext context) {
    final desk = _desk;
    final version = ref.watch(appVersionProvider).valueOrNull;
    final early = ref.watch(labsProvider).enabledCount;
    final answers = [
      ...(widget.signedOut ? _signIn : _everyday),
      if (!widget.signedOut && !ref.watch(payDirectOnlyProvider)) ..._money,
    ];

    return SettingsPage(
      title: 'Help',
      scrollKey: const ValueKey('help-scroll'),
      upper: (context, tone, look) {
        final write = SettingsButton(
          look: look,
          label: 'Write to us',
          icon: desk == null
              ? HugeIconsStroke.mail01
              : HugeIconsStroke.bubbleChat,
          solid: true,
          onTap: desk == null
              ? () => writeToSupportOrCopy(context)
              : () => _go(() => writeToAzaman(context)),
        );
        final other = desk != null
            ? SettingsButton(
                look: look,
                label: 'Send an email',
                icon: HugeIconsStroke.mail01,
                fill: tone.chipFill,
                ink: tone.upper.textPrimary,
                onTap: () => writeToSupportOrCopy(context),
              )
            : Tooltip(
                message: 'Copy the address',
                child: SettingsButton(
                  look: look,
                  label: 'Copy address',
                  icon: HugeIconsStroke.copy01,
                  fill: tone.chipFill,
                  ink: tone.upper.textPrimary,
                  onTap: () => copySupportAddress(context, 'Address copied.'),
                ),
              );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Write to a person',
              style: TextStyle(
                color: tone.upper.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            if (desk != null)
              Text(
                desk.hours.line,
                style: TextStyle(color: tone.upper.textSecondary, fontSize: 14),
              ),
            Text(
              kSupportEmail,
              style: TextStyle(color: tone.upper.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 14),
            if (settingsStacks(context)) ...[
              write,
              const SizedBox(height: 8),
              other,
            ] else
              Row(
                children: [
                  Expanded(child: write),
                  const SizedBox(width: 8),
                  Expanded(child: other),
                ],
              ),
          ],
        );
      },
      lower: (context, tone, look) {
        Widget row(SettingsDestination d, {String? value}) => SettingsRow(
          look: look,
          icon: d.icon,
          title: d.title,
          subtitle: d.subtitle,
          value: value,
          onTap: () => d.open(context),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (desk != null && desk.conversations.isNotEmpty) ...[
              SettingsCard(
                tone: tone,
                children: [
                  SettingsRow(
                    look: look,
                    icon: HugeIconsStroke.inbox,
                    title: 'Your messages',
                    subtitle: desk.conversations.any((c) => c.unread)
                        ? 'You have a new answer'
                        : 'What you wrote and our answers',
                    onTap: () =>
                        _go(() => context.push<void>(AzRoutes.support)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            SettingsGroupTitle('Quick answers', look: look),
            SettingsCard(
              tone: tone,
              children: [
                for (final item in answers) _AnswerRow(look: look, item: item),
              ],
            ),
            const SizedBox(height: 12),
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  look: look,
                  icon: SettingsDestination.reportProblem.icon,
                  title: SettingsDestination.reportProblem.title,
                  subtitle:
                      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                      ? 'Review your app version and recent exit reason if available before sending'
                      : SettingsDestination.reportProblem.subtitle,
                  onTap: () async {
                    final body = await problemReportBody(
                      version: version,
                      platform: defaultTargetPlatform,
                      web: kIsWeb,
                    );
                    if (!context.mounted) return;
                    await writeToSupportOrCopy(
                      context,
                      subject: 'A problem in the Azaman app',
                      body: body,
                    );
                  },
                ),
              ],
            ),
            SettingsGroupTitle('About', look: look),
            SettingsCard(
              tone: tone,
              children: [
                row(SettingsDestination.privacyPolicy),
                row(SettingsDestination.terms),
                SettingsRow(
                  look: look,
                  icon: SettingsDestination.licences.icon,
                  title: SettingsDestination.licences.title,
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'Azaman',
                    applicationVersion: version,
                  ),
                ),
                if (!widget.signedOut)
                  row(
                    SettingsDestination.labs,
                    // Unknown until the saved choices are read.
                    value: early == null
                        ? '—'
                        : early == 0
                        ? 'None on'
                        : '$early on',
                  ),
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.informationCircle,
                  title: 'Version',
                  value: version ?? '—',
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// A question that opens to its answer.
class _AnswerRow extends StatefulWidget {
  const _AnswerRow({required this.look, required this.item});

  final SettingsLook look;
  final _Answer item;

  @override
  State<_AnswerRow> createState() => _AnswerRowState();
}

class _AnswerRowState extends State<_AnswerRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    return Semantics(
      expanded: _open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsRow(
            look: look,
            icon: widget.item.icon,
            title: widget.item.question,
            trailing: Icon(
              _open ? HugeIconsStroke.arrowUp01 : HugeIconsStroke.arrowDown01,
              size: 16,
              color: look.quietInk,
            ),
            onTap: () {
              AzamanHaptics.toggle();
              setState(() => _open = !_open);
            },
          ),
          AnimatedSize(
            duration: MotionTokens.accessibleDuration(
              context,
              const Duration(milliseconds: 200),
            ),
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(63, 0, 16, 14),
                    child: Text(
                      widget.item.answer,
                      style: TextStyle(
                        color: look.quietInk,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
