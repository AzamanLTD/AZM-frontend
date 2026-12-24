// =============================================================================
// HELP & FAQ — the Support surface for the settings redesign (2026-10-16).
//
// Design contract (Phantom-inspired settings refresh):
//   • icon-first, sentence case, no ALL-CAPS enterprise labels;
//   • real answers only — every FAQ below documents behaviour that exists
//     in the codebase (STK-push MoMo deposits, payout destinations, KYC
//     tiers, AZM ID, biometric lock);
//   • two real ways to reach us: a message in the app, where the server has
//     the support desk, and the support address (utils/support_contact).
//     No answer time is promised, because none is set.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/support/support_parts.dart';
import 'package:azaman/services/support_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/support_contact.dart';

class _FaqItem {
  final IconData icon;
  final String question;
  final String answer;
  const _FaqItem(this.icon, this.question, this.answer);
}

const _faq = <_FaqItem>[
  _FaqItem(
    Icons.arrow_downward,
    'How do deposits work?',
    'Add a MoMo number under Money, then start a deposit. Azaman sends an '
        'STK push to that number; approve it on your phone and the funds '
        'settle to your balance once confirmed.',
  ),
  _FaqItem(
    Icons.arrow_outward,
    'Where do withdrawals arrive?',
    'Withdrawals go to a saved payout destination. Payout destinations '
        'live under Money in Settings, saved either as MoMo or as a crypto '
        'wallet address.',
  ),
  _FaqItem(
    Icons.verified_user_outlined,
    'What does verification (KYC) do?',
    'Verifying confirms your identity with our KYC provider. Start from '
        'Account, then Identity Verification; your status shows on your '
        'profile. Withdrawals arrive at payout destinations you verify '
        'yourself under Money, Accounts.',
  ),
  _FaqItem(
    Icons.badge_outlined,
    'What is my AZM ID?',
    'Your AZM ID is your public Azaman identity, like AZM-000123456. '
        'Share it instead of bank details: people can send to it and find '
        'your profile. It never reveals your balance.',
  ),
  _FaqItem(
    Icons.lock_outline,
    'How do I protect my account?',
    'Turn on the biometric lock under Security so sensitive actions ask '
        'for your fingerprint or face, and keep two-factor sign-in on. '
        'You can review recent sign-ins under Account Activity.',
  ),
];

class SupportScreen extends StatelessWidget {
  const SupportScreen({super.key, this.inApp = false});

  /// Asks the server whether people can write to Azaman in the app. Until it
  /// says yes, only the email address is offered.
  final bool inApp;

  @override
  Widget build(BuildContext context) {
    final colors = ThemeProvider.getColors(
      Theme.of(context).brightness == Brightness.dark
          ? AzamanTheme.dark
          : AzamanTheme.light,
    );

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: colors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Help & FAQ',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: ListView.builder(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        itemCount: _faq.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 12),
              child: Text(
                'Quick answers to the everyday questions.',
                style: TextStyle(color: colors.textTertiary, fontSize: 13),
              ),
            );
          }
          if (index == _faq.length + 1) {
            return inApp ? _Reach(colors: colors) : _WriteToUs(colors: colors);
          }
          final item = _faq[index - 1];
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.divider),
            ),
            child: ExpansionTile(
              initiallyExpanded: index == 1,
              tilePadding: const EdgeInsets.fromLTRB(16, 2, 12, 2),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              shape: const Border(),
              iconColor: colors.textTertiary,
              collapsedIconColor: colors.textTertiary,
              onExpansionChanged: (_) => AzamanHaptics.toggle(),
              title: Row(
                children: [
                  Icon(item.icon, color: colors.accent, size: 19),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      item.question,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 31),
                  child: Text(
                    item.answer,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The ways to reach Azaman: a message in the app where the server takes one,
/// and the email address always.
class _Reach extends ConsumerStatefulWidget {
  const _Reach({required this.colors});

  final AzamanColors colors;

  @override
  ConsumerState<_Reach> createState() => _ReachState();
}

class _ReachState extends ConsumerState<_Reach> {
  SupportList? _list;
  StreamSubscription<String>? _news;

  @override
  void initState() {
    super.initState();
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
      final list = await ref.read(supportServiceProvider).list();
      if (mounted) setState(() => _list = list);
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
    final colors = widget.colors;
    final list = _list;
    if (list == null) return _WriteToUs(colors: colors);
    return Column(
      children: [
        _ContactRow(
          colors: colors,
          icon: HugeIconsStroke.bubbleChat,
          title: 'Write to us',
          subtitle: list.hours.line,
          onTap: () => _go(() => writeToAzaman(context)),
        ),
        if (list.conversations.isNotEmpty)
          _ContactRow(
            colors: colors,
            icon: HugeIconsStroke.inbox,
            title: 'Your messages',
            subtitle: list.conversations.any((c) => c.unread)
                ? 'You have a new answer'
                : 'What you wrote and our answers',
            onTap: () => _go(() => context.push<void>(AzRoutes.support)),
          ),
        _WriteToUs(colors: colors, title: 'Send an email'),
      ],
    );
  }
}

/// Opens a message to support, or copies the address when the phone has no
/// mail app. The address itself is always readable.
class _WriteToUs extends StatelessWidget {
  final AzamanColors colors;
  final String title;
  const _WriteToUs({required this.colors, this.title = 'Write to us'});

  Future<void> _write(BuildContext context) async {
    AzamanHaptics.nav();
    if (await writeToSupport() || !context.mounted) return;
    await _copy(context, 'No mail app on this phone. Address copied.');
  }

  Future<void> _copy(BuildContext context, String said) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(const ClipboardData(text: kSupportEmail));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
  }

  @override
  Widget build(BuildContext context) => _ContactRow(
    colors: colors,
    icon: HugeIconsStroke.mail01,
    title: title,
    subtitle: kSupportEmail,
    onTap: () => _write(context),
    trailing: IconButton(
      tooltip: 'Copy the address',
      icon: Icon(HugeIconsStroke.copy01, color: colors.textTertiary, size: 19),
      onPressed: () => _copy(context, 'Address copied.'),
    ),
  );
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.colors,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final AzamanColors colors;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Material(
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        leading: Icon(icon, color: colors.accent, size: 21),
        minLeadingWidth: 19,
        title: Text(
          title,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        trailing: trailing,
        onTap: onTap,
      ),
    ),
  );
}
