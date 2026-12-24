// =============================================================================
// HELP — write to a person, a few quick answers, and what the app is.
//
//   • every answer describes something the app does today; an answer about a
//     feature that waits is not shown while it waits;
//   • one real contact: the support address (utils/support_contact). No
//     answer time is promised, because none is set;
//   • "Report a problem" starts an email the person can read before sending.
// =============================================================================

import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/app_version_provider.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/support_contact.dart';

typedef _Answer = ({IconData icon, String question, String answer});

const _everyday = <_Answer>[
  (
    icon: HugeIconsStroke.deliveryBox01,
    question: 'Something is wrong with my order',
    answer:
        'Open Orders from the top of Marketplace and choose the order to see '
        'where it is. If that does not settle it, write to us with the name '
        'of the store and the day you ordered.',
  ),
  (
    icon: HugeIconsStroke.key01,
    question: 'I cannot sign in',
    answer:
        'Continue with the same Google or Apple account you joined with. If '
        'you no longer have it, write to us and tell us your Azaman handle.',
  ),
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

class SupportScreen extends ConsumerWidget {
  const SupportScreen({super.key});

  static Future<void> _write(
    BuildContext context, {
    String? subject,
    String? body,
  }) async {
    if (await writeToSupport(subject: subject, body: body) ||
        !context.mounted) {
      return;
    }
    await _copy(context, 'No mail app on this phone. Address copied.');
  }

  static Future<void> _copy(BuildContext context, String said) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(const ClipboardData(text: kSupportEmail));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).valueOrNull;
    final early = ref.watch(labsProvider).enabledCount;
    final answers = [
      ..._everyday,
      if (!ref.watch(launchEditionProvider)) ..._money,
    ];

    return SettingsPage(
      title: 'Help',
      scrollKey: const ValueKey('help-scroll'),
      upper: (context, tone, look) {
        final write = SettingsButton(
          look: look,
          label: 'Write to us',
          icon: HugeIconsStroke.mail01,
          solid: true,
          onTap: () => _write(context),
        );
        final copy = Tooltip(
          message: 'Copy the address',
          child: SettingsButton(
            look: look,
            label: 'Copy address',
            icon: HugeIconsStroke.copy01,
            fill: tone.chipFill,
            ink: tone.upper.textPrimary,
            onTap: () => _copy(context, 'Address copied.'),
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
            Text(
              kSupportEmail,
              style: TextStyle(color: tone.upper.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 14),
            if (settingsStacks(context)) ...[
              write,
              const SizedBox(height: 8),
              copy,
            ] else
              Row(
                children: [
                  Expanded(child: write),
                  const SizedBox(width: 8),
                  Expanded(child: copy),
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
                  subtitle: SettingsDestination.reportProblem.subtitle,
                  onTap: () => _write(
                    context,
                    subject: 'A problem in the Azaman app',
                    body:
                        'What happened:\n\n\n'
                        'Azaman ${version ?? '(version not known)'} on '
                        '${Platform.isIOS ? 'iPhone' : 'Android'}, '
                        '${Platform.operatingSystemVersion}',
                  ),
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
