import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/choose_username_sheet.dart';
import 'package:azaman/screens/settings/contact_details.dart';
import 'package:azaman/screens/settings/person_card.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings_screen.dart' show identityWord;
import 'package:azaman/utils/plain_error.dart';

/// Who the person is to Azaman: contact, identity and their data.
class YourAccountScreen extends ConsumerWidget {
  const YourAccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).value;
    final contact = ref.watch(contactDetailsProvider);
    final known = contact.valueOrNull;
    Future<void> reload() async {
      ref.invalidate(contactDetailsProvider);
      try {
        await ref.read(contactDetailsProvider.future);
      } catch (_) {
        // The page itself says so.
      }
    }

    return SettingsPage(
      title: 'Your account',
      scrollKey: const ValueKey('your-account-scroll'),
      onRefresh: reload,
      upper: (context, tone, look) {
        final qr = SettingsButton(
          look: look,
          label: 'My QR code',
          icon: SettingsDestination.myQr.icon,
          fill: tone.chipFill,
          ink: tone.upper.textPrimary,
          onTap: () => SettingsDestination.myQr.open(context),
        );
        final edit = SettingsButton(
          look: look,
          label: 'Edit profile',
          solid: true,
          onTap: () => SettingsDestination.editProfile.open(context),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PersonCard(
              tone: tone,
              user: user,
              second: user?.azamanId == null
                  ? 'Azaman ID: —'
                  : 'Azaman ID: ${formatAzamanNumber(user!.azamanId)}',
              spokenAction: 'Open your Azaman ID card',
              onTap: () => SettingsDestination.azamanId.open(context),
            ),
            const SizedBox(height: 12),
            if (settingsStacks(context)) ...[
              qr,
              const SizedBox(height: 8),
              edit,
            ] else
              Row(
                children: [
                  Expanded(child: qr),
                  const SizedBox(width: 8),
                  Expanded(child: edit),
                ],
              ),
          ],
        );
      },
      lower: (context, tone, look) {
        Widget row(
          SettingsDestination d, {
          String? value,
          bool danger = false,
        }) => SettingsRow(
          look: look,
          icon: d.icon,
          title: d.title,
          subtitle: d.subtitle,
          value: value,
          danger: danger,
          onTap: () => d.open(context),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (user != null) ...[
              SettingsGroupTitle('Username', look: look),
              SettingsCard(
                tone: tone,
                children: [
                  if (mayChooseUsername(user.username))
                    SettingsRow(
                      key: const ValueKey('choose-username'),
                      look: look,
                      icon: HugeIconsStroke.userEdit01,
                      title: 'Choose your username',
                      subtitle: 'What friends find you by',
                      onTap: () => showChooseUsernameSheet(
                        context,
                        now: user.username,
                        name: user.displayName,
                      ),
                    )
                  else
                    SettingsRow(
                      key: const ValueKey('change-username'),
                      look: look,
                      icon: HugeIconsStroke.user,
                      title: '@${user.username}',
                      subtitle: 'What friends find you by. Tap to change it',
                      onTap: () =>
                          showChooseUsernameSheet(context, now: user.username),
                    ),
                ],
              ),
            ],
            SettingsGroupTitle('Contact', look: look),
            if (known == null && contact.hasError)
              SettingsProblem(
                tone: tone,
                text: plainError(contact.error, fallback: 'Try again.'),
                onRetry: reload,
              )
            else
              SettingsCard(
                tone: tone,
                children: [
                  SettingsRow(
                    look: look,
                    icon: SettingsDestination.phone.icon,
                    title: SettingsDestination.phone.title,
                    subtitle: known == null
                        ? '—'
                        : known.phone == null
                        ? 'Add a number'
                        : maskedPhone(known.phone!),
                    value: known?.phone != null && known!.phoneVerified == true
                        ? 'Verified'
                        : null,
                    onTap: () => SettingsDestination.phone.open(context),
                  ),
                  // The address belongs to the sign-in: there is no way to
                  // change it in the app, so the row goes nowhere.
                  SettingsRow(
                    look: look,
                    icon: SettingsDestination.email.icon,
                    title: SettingsDestination.email.title,
                    subtitle: known == null
                        ? '—'
                        : known.email == null
                        ? 'None saved'
                        : maskedEmail(known.email!),
                  ),
                ],
              ),
            SettingsGroupTitle('Identity', look: look),
            SettingsCard(
              tone: tone,
              children: [
                row(
                  SettingsDestination.identity,
                  value: user == null ? '—' : identityWord(user.kycStatus),
                ),
              ],
            ),
            SettingsGroupTitle('Your data', look: look),
            SettingsCard(
              tone: tone,
              children: [
                row(SettingsDestination.dataExport),
                row(SettingsDestination.delete, danger: true),
              ],
            ),
          ],
        );
      },
    );
  }
}
