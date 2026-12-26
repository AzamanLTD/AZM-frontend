// =============================================================================
// AZAMAN — SETTINGS
//
// A few rows in three groups; each opens one subject. The person, their work
// and the search sit on the upper tone. Every other choice lives on the page
// its row opens, and the search finds it there.
//
// A row is here only when it does what it says, and a value shows only when
// it is known. Pieces: lib/screens/settings/.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/models/currency_model.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/choices/notification_choices.dart';
import 'package:azaman/screens/settings/person_card.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/screens/settings/settings_search.dart';
import 'package:azaman/screens/settings/work_card.dart';
import 'package:azaman/services/phone_notices.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

export 'package:azaman/screens/settings/settings_destination.dart'
    show SettingsDestination;
export 'package:azaman/widgets/two_tone/az_rows.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).value;
    return SettingsPage(
      title: 'Settings',
      scrollKey: const ValueKey('settings-scroll'),
      upper: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PersonCard(
            tone: tone,
            user: user,
            second: switch (PersonName.handle(user?.username)) {
              '' => formatAzamanNumber(user?.azamanId),
              final handle => handle,
            },
            showVerified: true,
            spokenAction: 'Edit profile',
            onTap: () => SettingsDestination.editProfile.open(context),
            trailing: Tooltip(
              message: 'Show my QR code',
              child: Semantics(
                button: true,
                label: 'Show my QR code',
                excludeSemantics: true,
                onTap: () => SettingsDestination.myQr.open(context),
                child: Material(
                  color: tone.upperFill,
                  shape: settingsShape(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const ValueKey('settings-qr'),
                    onTap: () => SettingsDestination.myQr.open(context),
                    child: SizedBox.square(
                      dimension: 46,
                      child: Icon(
                        HugeIconsStroke.qrCode01,
                        size: 22,
                        color: tone.upper.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          WorkCard(tone: tone),
          const SizedBox(height: 10),
          SettingsSearchBar(tone: tone),
        ],
      ),
      lower: (context, tone, look) => _Rows(tone: tone, look: look, user: user),
    );
  }
}

class _Rows extends ConsumerWidget {
  const _Rows({required this.tone, required this.look, required this.user});

  final AzTwoTone tone;
  final SettingsLook look;
  final User? user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final storage = ref.watch(phoneStorageProvider).valueOrNull;
    final devices = ref.watch(signedInDevicesProvider).valueOrNull?.length;
    final codes = ref.watch(backupCodesLeftProvider).valueOrNull;
    bool offered(SettingsDestination d) =>
        ref.watch(settingsOfferedProvider(d));

    Widget row(SettingsDestination d, {String? value, bool bare = false}) =>
        SettingsRow(
          look: look,
          icon: d.icon,
          title: d.title,
          subtitle: bare ? null : d.subtitle,
          value: value,
          onTap: () => d.open(context),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (user?.kycStatus == KycStatus.rejected) ...[
          SettingsReminder(
            look: look,
            icon: SettingsDestination.identity.icon,
            title: 'Your identity check did not pass',
            subtitle: 'See why and try again',
            onTap: () => SettingsDestination.identity.open(context),
          ),
          const SizedBox(height: 12),
        ] else if (codes != null &&
            codes.authenticatorOn &&
            codes.left == 0) ...[
          SettingsReminder(
            look: look,
            icon: SettingsDestination.backupCodes.icon,
            title: 'Save your backup codes',
            subtitle: 'They let you in if you lose this phone',
            onTap: () => SettingsDestination.backupCodes.open(context),
          ),
          const SizedBox(height: 12),
        ],
        SettingsCard(
          tone: tone,
          children: [
            row(
              SettingsDestination.yourAccount,
              // Unknown until the account is read. Someone who has not
              // started the check sees no value at all.
              value: user == null ? '—' : identityWord(user!.kycStatus),
            ),
            row(
              SettingsDestination.security,
              value: switch (devices) {
                null || 0 => null,
                1 => '1 device',
                final n => '$n devices',
              },
            ),
            row(SettingsDestination.privacy),
            if (offered(SettingsDestination.accounts))
              row(SettingsDestination.accounts),
          ],
        ),
        const SizedBox(height: 12),
        SettingsCard(
          tone: tone,
          children: [
            row(
              SettingsDestination.notifications,
              value: notificationsWord(
                ref.watch(phoneNoticesProvider).valueOrNull,
                ref.watch(notificationChoicesProvider).value?.push,
              ),
            ),
            row(SettingsDestination.chats),
            row(
              SettingsDestination.theme,
              value: theme.matchesPhone
                  ? 'Match phone'
                  : ThemeProvider.getColors(theme.currentTheme).name,
            ),
            row(
              SettingsDestination.storage,
              value: storage == null ? null : sizeWords(storage.total),
            ),
            // Cedi is the only currency: nothing to choose.
            if (!ref.watch(cediOnlyProvider))
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.coins01,
                title: 'Display currency',
                value: ref.watch(currencyProvider).name.toUpperCase(),
                onTap: () => _pickCurrency(context, ref),
              ),
          ],
        ),
        const SizedBox(height: 12),
        SettingsCard(
          tone: tone,
          children: [
            row(SettingsDestination.help),
            row(SettingsDestination.refer, bare: true),
            if (offered(SettingsDestination.rewards))
              row(SettingsDestination.rewards),
          ],
        ),
        const SizedBox(height: 12),
        Material(
          color: tone.lowerCard,
          shape: settingsShape(30),
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: () => _confirmSignOut(context, ref),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Text(
                      'Sign out',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: look.danger,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pickCurrency(BuildContext context, WidgetRef ref) async {
    final colors = tone.upper;
    final current = ref.read(currencyProvider);
    final picked = await AzamanSheet.showWhisper<DisplayCurrency>(
      context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in const [
            DisplayCurrency.ghs,
            DisplayCurrency.usdc,
          ])
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                onTap: () => Navigator.pop(sheet, option),
                title: Text(
                  option.name.toUpperCase(),
                  style: TextStyle(color: colors.textPrimary),
                ),
                trailing: option == current
                    ? Icon(
                        HugeIconsStroke.checkmarkCircle02,
                        color: colors.accent,
                      )
                    : null,
              ),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
    if (picked != null && picked != current) {
      ref.read(currencyProvider.notifier).set(picked);
    }
  }

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    AzamanHaptics.nav();
    final confirm = await AzamanConfirmSheet.show(
      context,
      title: 'Sign out?',
      message:
          'You will need to sign in again to use your account on this phone.',
      confirmLabel: 'Yes, sign out',
      cancelLabel: 'Cancel',
      destructive: true,
      icon: HugeIconsStroke.logout01,
    );
    if (confirm != true || !context.mounted) return;
    // Wait for the session to end before the login page opens: a logout still
    // running behind it could tear down the next login.
    try {
      await ref.read(authProvider).logout();
    } catch (e) {
      debugPrint('[Settings] sign out failed: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not sign out. Please try again.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    // go() replaces the whole stack, so back can never return to the
    // signed-in shell.
    if (context.mounted) context.go(AzRoutes.login);
  }
}

/// Whether notifications reach the person. Null while either side is unknown:
/// the phone may be blocking what the account has on.
String? notificationsWord(PhoneNotices? phone, bool? push) => switch (phone) {
  PhoneNotices.blocked => 'Blocked by phone',
  PhoneNotices.notAsked => 'Not allowed yet',
  _ when push == false => 'Off',
  PhoneNotices.allowed when push == true => 'On',
  _ => null,
};

/// Where the identity check stands, in one or two words. Null for someone who
/// has not started it.
String? identityWord(KycStatus? status) => switch (status) {
  KycStatus.verified => 'Verified',
  KycStatus.pending => 'Being checked',
  KycStatus.rejected => 'Needs you',
  _ => null,
};
