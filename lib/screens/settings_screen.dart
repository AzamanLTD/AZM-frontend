// =============================================================================
// AZAMAN — SETTINGS SCREEN
//
// Plan part F.3. The page wears Home's two tones through [AzTwoToneFrame]:
//
//   * UPPER tone: the title, the member's identity (squircle avatar, handle,
//     Azaman number, verified mark) and a search bar;
//   * LOWER tone: the settings, grouped on soft cards in the card colour.
//
// Every destination, toggle and sheet that existed before still exists and
// still behaves the same; this file changes how they are laid out, not what
// they do. Rules held here:
//
//   * unknown values read "—", never 0 and never a guess;
//   * a row that does nothing is an information row (no chevron, no ripple);
//   * nothing claims to be saved: toggles show the stored value and the
//     provider that owns them does the saving;
//   * no glow and no drop shadow; squircle shapes; Hugeicons;
//   * no ambient animation of its own. The only motion on the page is the
//     toggle (which snaps under reduced motion) and the sheets (which follow
//     the app's motion tokens), so Full, Lite and Still look the same here;
//   * rows grow with the text size: at large sizes the value moves under the
//     title instead of squeezing it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/azaman_id/azaman_id_screen.dart';
import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/models/currency_model.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/settings_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/account_activity_screen.dart';
import 'package:azaman/screens/account_deactivation_screen.dart';
import 'package:azaman/screens/accounts_screen.dart';
import 'package:azaman/screens/azaman_store_screen.dart';
import 'package:azaman/screens/change_password_screen.dart';
import 'package:azaman/screens/kyc_verification_screen.dart';
import 'package:azaman/rewards/rewards_screen.dart';
import 'package:azaman/screens/blocked_people_screen.dart';
import 'package:azaman/screens/labs_screen.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/screens/referral_screen.dart';
import 'package:azaman/screens/security_settings.dart';
import 'package:azaman/screens/share_profile_screen.dart';
import 'package:azaman/screens/support_screen.dart';
import 'package:azaman/screens/theme_picker_screen.dart';
import 'package:azaman/services/biometric_service.dart';
import 'package:azaman/services/legal_links.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/sensory_preferences_section.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/work_shell_screen.dart';
import 'package:go_router/go_router.dart' show GoRouterHelper;

/// Every place Settings can open. One list feeds the rows on the page and the
/// search sheet, so a row and its search result can never point to different
/// places.
enum SettingsDestination {
  editProfile(
    'Edit Profile',
    'Name, photo, personal details',
    'profile name photo bio phone handle',
  ),
  myQr(
    'My QR code',
    'Your handle and Azaman number to scan',
    'qr code share handle azaman number scan',
  ),
  azamanId(
    'Azaman ID',
    'Your card, Seal and QR',
    'azaman id card seal verified number qr share link scan',
  ),
  identity(
    'Identity Verification',
    'Verify your identity with Dojah',
    'kyc verify identity id verified',
  ),
  refer(
    'Invite friends',
    'Share your own link',
    'invite referral friends rewards',
  ),
  rewards(
    'Rewards',
    'Progress and vouchers from your stores',
    'loyalty vouchers stamps store rewards draw streak',
  ),
  accounts(
    'Accounts',
    'Deposits and payout destinations',
    'bank momo payout deposit wallet',
  ),
  theme('Theme', null, 'appearance dark light card colour skin'),
  labs('Labs', 'Early features, off by default', 'experiments beta early'),
  security(
    'Security & PIN',
    'Sign-in protection',
    'pin biometrics fingerprint face two-factor lock',
  ),
  password('Change Password', 'Update your credentials', 'credentials login'),
  activity(
    'Account Activity',
    'Recent sign-ins and changes',
    'devices sessions logins history log',
  ),
  help('Help & FAQ', 'Quick answers', 'support contact questions'),
  workplace(
    'Workplace',
    'Shifts, team and pay',
    'work job shift staff employee team payroll',
  ),
  moneyLock(
    'Money lock',
    'How balances are unlocked and protected',
    'money lock hide balance unlock privacy',
  ),
  devices(
    'Signed-in devices',
    'See where you are signed in and sign out',
    'sessions sign out remote logout phones',
  ),
  blocked(
    'Blocked people',
    'See who you have blocked and unblock them',
    'block blocked unblock report privacy people',
  ),
  dataExport(
    'Download your data',
    'Copy your profile, contacts and payments',
    'export download copy privacy',
  ),
  cardSkins(
    'Card skins',
    'Change how your card looks',
    'store skin card design colour',
  ),
  delete(
    'Delete Account',
    'Ask for your account and data to be deleted',
    'deactivate remove close data',
  );

  const SettingsDestination(this.title, this.subtitle, this._keywords);

  final String title;
  final String? subtitle;
  final String _keywords;

  IconData get icon => switch (this) {
    editProfile => HugeIconsStroke.user,
    myQr => HugeIconsStroke.qrCode01,
    azamanId => HugeIconsStroke.userIdVerification,
    identity => HugeIconsStroke.checkmarkBadge02,
    refer => HugeIconsStroke.gift,
    rewards => HugeIconsStroke.giftCard,
    accounts => HugeIconsStroke.wallet01,
    theme => HugeIconsStroke.paintBoard,
    labs => HugeIconsStroke.labs,
    security => HugeIconsStroke.shield01,
    password => HugeIconsStroke.lockKey,
    activity => HugeIconsStroke.clock01,
    help => HugeIconsStroke.helpCircle,
    workplace => HugeIconsStroke.userAccount,
    moneyLock => HugeIconsStroke.safe,
    devices => HugeIconsStroke.smartPhone01,
    blocked => HugeIconsStroke.userBlock01,
    dataExport => HugeIconsStroke.cloudDownload,
    cardSkins => HugeIconsStroke.paintBrush01,
    delete => HugeIconsStroke.userRemove01,
  };

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) ||
        (subtitle?.toLowerCase().contains(q) ?? false) ||
        _keywords.contains(q);
  }

  /// Opens the destination. The same transitions the rows used before.
  void open(BuildContext context) {
    switch (this) {
      case editProfile:
        // The GENUINE editor (photo, display name, bio, phone with save).
        // The one Profile page (photo, name, bio, phone with save).
        // Retired: the read-only identity view, which is never
        // labelled "Edit Profile".
        pushWithVerticalTransition(context, const ProfileScreen());
      case myQr:
        pushWithVerticalTransition(context, const ShareProfileScreen());
      case azamanId:
        pushWithVerticalTransition(context, const AzamanIdScreen());
      case identity:
        pushWithVerticalTransition(context, const KycVerificationScreen());
      case refer:
        pushWithVerticalTransition(context, const ReferralScreen());
      case rewards:
        pushWithVerticalTransition(context, const RewardsScreen());
      case accounts:
        pushWithVerticalTransition(context, const AccountsScreen());
      case theme:
        AzamanHaptics.nav();
        pushWithVerticalTransition(context, const ThemePickerScreen());
      case labs:
        AzamanHaptics.nav();
        pushWithVerticalTransition(context, const LabsScreen());
      case security:
        pushWithVerticalTransition(context, const SecuritySettingsScreen());
      case password:
        pushWithVerticalTransition(context, const ChangePasswordScreen());
      case activity:
        pushWithVerticalTransition(context, const AccountActivityScreen());
      case help:
        pushWithVerticalTransition(context, const SupportScreen(inApp: true));
      case workplace:
        openWorkMode(context);
      case blocked:
        pushWithVerticalTransition(context, const BlockedPeopleScreen());
      case moneyLock:
      case devices:
      case dataExport:
        // These live inside the Security screen today.
        pushWithVerticalTransition(context, const SecuritySettingsScreen());
      case cardSkins:
        pushWithVerticalTransition(context, const AzamanStoreScreen());
      case delete:
        pushWithVerticalTransition(context, const AccountDeactivationScreen());
    }
  }
}

/// The app version, read once. Null until known (or if it cannot be read),
/// and the row then shows "—" rather than a made-up number.
final _appVersionProvider = FutureProvider<String?>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return info.version.isEmpty ? null : 'v${info.version}';
  } catch (_) {
    return null;
  }
});

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AzTwoToneFrame(
      title: 'Settings',
      scrollKey: const ValueKey('settings-scroll'),
      upper: (context, tone) => _UpperSection(tone: tone),
      lower: (context, tone) => _LowerSection(tone: tone),
    );
  }
}

// =============================================================================
// UPPER TONE — identity and search
// =============================================================================

class _UpperSection extends ConsumerWidget {
  final AzTwoTone tone;
  const _UpperSection({required this.tone});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _IdentityHeader(tone: tone, user: user),
          const SizedBox(height: 14),
          _SearchBar(tone: tone),
        ],
      ),
    );
  }
}

/// The identity moment: squircle avatar, handle, Azaman number, verified mark.
/// One tap opens the genuine editor.
class _IdentityHeader extends StatelessWidget {
  final AzTwoTone tone;
  final User? user;
  const _IdentityHeader({required this.tone, required this.user});

  static const double _avatar = 64;

  @override
  Widget build(BuildContext context) {
    final colors = tone.upper;
    final name = user?.profileName ?? '';
    // Unknown while the account loads: a dash, not "Guest".
    final handle = name.isEmpty
        ? '—'
        : user?.displayName?.trim().isNotEmpty == true
        ? name
        : '@$name';
    final number = (user?.azamanId?.isNotEmpty ?? false)
        ? user!.azamanId!
        : '—';
    final verified = user?.kycStatus == KycStatus.verified;

    return Semantics(
      button: true,
      label: 'Edit profile, $handle',
      excludeSemantics: true,
      child: Material(
        color: tone.chipFill,
        shape: const ContinuousRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(40)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            AzamanHaptics.nav();
            pushWithVerticalTransition(context, const ProfileScreen());
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                ClipPath(
                  clipper: const ShapeBorderClipper(
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.all(Radius.circular(26)),
                    ),
                  ),
                  child: SizedBox(
                    width: _avatar,
                    height: _avatar,
                    child: (user?.profilePictureUrl?.isNotEmpty ?? false)
                        ? AzamanNetworkImage(
                            imageUrl: user!.profilePictureUrl,
                            width: _avatar,
                            height: _avatar,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => _Initials(colors, name),
                            errorWidget: (_, __, ___) =>
                                _Initials(colors, name),
                          )
                        : _Initials(colors, name),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // One unbroken word: shrink it before it would split
                      // in the middle.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          handle,
                          maxLines: 1,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: ShapeDecoration(
                              color: colors.textPrimary.withValues(alpha: 0.08),
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              number,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                          if (verified)
                            Icon(
                              HugeIconsSolid.checkmarkBadge02,
                              color: colors.success,
                              size: 18,
                              semanticLabel: 'Verified',
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  color: colors.textTertiary,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Initials extends StatelessWidget {
  final AzamanColors colors;
  final String name;
  const _Initials(this.colors, this.name);

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: colors.textPrimary.withValues(alpha: 0.10),
      child: Center(
        child: Text(
          name.isEmpty ? '—' : name.substring(0, 1).toUpperCase(),
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// A tappable bar (not a text field, so the page keeps one scroll view). It
/// opens the search sheet.
class _SearchBar extends StatelessWidget {
  final AzTwoTone tone;
  const _SearchBar({required this.tone});

  @override
  Widget build(BuildContext context) {
    final colors = tone.upper;
    return Semantics(
      button: true,
      label: 'Search settings',
      excludeSemantics: true,
      child: Material(
        color: tone.chipFill,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('settings-search'),
          onTap: () {
            AzamanHaptics.nav();
            _openSearch(context, tone);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    HugeIconsStroke.search01,
                    color: colors.textTertiary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Search settings',
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _openSearch(BuildContext context, AzTwoTone tone) {
  return AzamanSheet.showPanel<void>(
    context,
    builder: (ctx, controller) =>
        _SearchSheet(tone: tone, controller: controller, pageContext: context),
  );
}

class _SearchSheet extends StatefulWidget {
  final AzTwoTone tone;
  final ScrollController controller;
  final BuildContext pageContext;
  const _SearchSheet({
    required this.tone,
    required this.controller,
    required this.pageContext,
  });

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = widget.tone.upper;
    final results = [
      for (final d in SettingsDestination.values)
        if (d.matches(_query) &&
            (d != SettingsDestination.accounts ||
                !ProviderScope.containerOf(
                  widget.pageContext,
                  listen: false,
                ).read(accountsPageWaitsProvider)) &&
            (d != SettingsDestination.rewards ||
                ProviderScope.containerOf(
                  widget.pageContext,
                  listen: false,
                ).read(labEnabledProvider(LabIds.storeRewards))))
          d,
    ];
    return ListView(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        TextField(
          key: const ValueKey('settings-search-field'),
          autofocus: true,
          onChanged: (v) => setState(() => _query = v),
          style: TextStyle(color: colors.textPrimary, fontSize: 16),
          cursorColor: colors.textPrimary,
          decoration: InputDecoration(
            hintText: 'Search settings',
            hintStyle: TextStyle(color: colors.textTertiary),
            prefixIcon: Icon(
              HugeIconsStroke.search01,
              color: colors.textTertiary,
              size: 20,
            ),
            filled: true,
            fillColor: widget.tone.chipFill,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(28)),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (results.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'No settings match that.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, fontSize: 14),
            ),
          )
        else
          for (final d in results)
            ListTile(
              key: ValueKey('settings-result-${d.name}'),
              minVerticalPadding: 12,
              leading: Icon(d.icon, color: colors.textPrimary, size: 22),
              title: Text(
                d.title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: d.subtitle == null
                  ? null
                  : Text(
                      d.subtitle!,
                      style: TextStyle(color: colors.textSecondary),
                    ),
              onTap: () {
                Navigator.of(context).pop();
                d.open(widget.pageContext);
              },
            ),
      ],
    );
  }
}

// =============================================================================
// LOWER TONE — the settings
// =============================================================================

class _LowerSection extends ConsumerWidget {
  final AzTwoTone tone;
  const _LowerSection({required this.tone});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeNotifier = ref.watch(themeProvider);
    final settings = ref.watch(settingsProvider);
    final user = ref.watch(currentUserProvider).value;
    final colors = tone.lower;
    final themeLabel = ThemeProvider.getColors(themeNotifier.currentTheme).name;
    final cardLabel = themeNotifier.cardVariant.label;
    final version = ref.watch(_appVersionProvider).value ?? '—';
    final labsEnabled = ref.watch(labsProvider).enabledCount;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── 2. ACCOUNT AND AZAMAN ID ───────────────────────────────────
          _GroupTitle('Account and Azaman ID', tone: tone),
          _Group(
            tone: tone,
            children: [
              _NavRow(
                tone: tone,
                dest: SettingsDestination.editProfile,
                onTap: SettingsDestination.editProfile.open,
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.azamanId,
                onTap: SettingsDestination.azamanId.open,
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.myQr,
                onTap: SettingsDestination.myQr.open,
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.identity,
                // Unknown until the account loads: "—". An unverified
                // member sees no chip at all (no decoration).
                trailingText: user == null
                    ? '—'
                    : _kycChipLabel(user.kycStatus),
                onTap: SettingsDestination.identity.open,
              ),
              // Launch edition: Accounts holds only waiting features.
              if (!ref.watch(accountsPageWaitsProvider))
                _NavRow(
                  tone: tone,
                  dest: SettingsDestination.accounts,
                  onTap: SettingsDestination.accounts.open,
                ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.refer,
                onTap: SettingsDestination.refer.open,
              ),
              // Store rewards: only while the Labs flag is on (off by default).
              if (ref.watch(labEnabledProvider(LabIds.storeRewards)))
                _NavRow(
                  tone: tone,
                  dest: SettingsDestination.rewards,
                  onTap: SettingsDestination.rewards.open,
                ),
            ],
          ),

          // ── 3. PRIVACY AND SECURITY ────────────────────────────────────
          _GroupTitle('Privacy and security', tone: tone),
          _Group(
            tone: tone,
            children: [
              FutureBuilder<bool>(
                future: BiometricService().isEnabled,
                builder: (context, snapshot) {
                  // The chip reads the same store the Security screen's
                  // toggle writes, and claims nothing about two-factor: the
                  // app has no authoritative 2FA status to read.
                  final bio = snapshot.data == true;
                  return _NavRow(
                    tone: tone,
                    dest: SettingsDestination.security,
                    trailingText: bio ? 'Biometrics on' : null,
                    onTap: SettingsDestination.security.open,
                  );
                },
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.moneyLock,
                // The live state of the lock, from the same controller the
                // money surfaces read. While it is checking, no chip.
                trailingText: _moneyLockLabel(ref.watch(moneyAccessProvider)),
                onTap: SettingsDestination.moneyLock.open,
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.devices,
                onTap: SettingsDestination.devices.open,
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.blocked,
                onTap: SettingsDestination.blocked.open,
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.password,
                onTap: SettingsDestination.password.open,
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.activity,
                onTap: SettingsDestination.activity.open,
              ),
            ],
          ),

          // ── 4. NOTIFICATIONS ───────────────────────────────────────────
          _GroupTitle('Notifications', tone: tone),
          _Group(
            tone: tone,
            children: [
              _ToggleRow(
                tone: tone,
                icon: HugeIconsStroke.notification01,
                title: 'Push Notifications',
                value: settings.pushNotifications,
                onChanged: settings.setPushNotifications,
              ),
              _ToggleRow(
                tone: tone,
                icon: HugeIconsStroke.bubbleChat,
                title: 'Chat Messages',
                value: settings.chatNotifications,
                onChanged: settings.setChatNotifications,
              ),
            ],
          ),

          // ── 1. WORK AND BUSINESS ───────────────────────────────────────
          _GroupTitle('Work and business', tone: tone),
          _Group(
            tone: tone,
            children: [
              // Employees only (the same check the drawer uses): the row does
              // not exist for anyone else, so there is no dead entry.
              if (ref.watch(myEmployeeProvider).value != null)
                _NavRow(
                  tone: tone,
                  dest: SettingsDestination.workplace,
                  trailingText: ref
                      .watch(currentWorkplaceProvider)
                      ?.businessName,
                  onTap: SettingsDestination.workplace.open,
                ),
            ],
          ),

          // ── 5. APPEARANCE ──────────────────────────────────────────────
          _GroupTitle('Appearance', tone: tone),
          _Group(
            tone: tone,
            children: [
              _NavRow(
                tone: tone,
                dest: SettingsDestination.theme,
                trailingText: '$themeLabel \u00b7 $cardLabel card',
                onTap: SettingsDestination.theme.open,
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.cardSkins,
                onTap: SettingsDestination.cardSkins.open,
              ),
              _InfoOrNavRow(
                tone: tone,
                icon: HugeIconsStroke.coins01,
                title: 'Display Currency',
                trailingText: ref.watch(currencyProvider).name.toUpperCase(),
                // Cedi is the only currency at launch: nothing to choose.
                onTap: ref.watch(launchEditionProvider)
                    ? null
                    : (context) => _pickFromList(
                        context,
                        colors,
                        title: 'Display Currency',
                        options: const ['USDC', 'GHS'],
                        current: ref.read(currencyProvider).name.toUpperCase(),
                        onPicked: (v) {
                          ref
                              .read(currencyProvider.notifier)
                              .set(
                                v == 'GHS'
                                    ? DisplayCurrency.ghs
                                    : DisplayCurrency.usdc,
                              );
                        },
                      ),
              ),
              // HONEST scope: the app is English-only today, so this is an
              // information row. A picker would store a choice the app never
              // follows.
              _InfoOrNavRow(
                tone: tone,
                icon: HugeIconsStroke.translate,
                title: 'Language',
                trailingText: 'English',
              ),
            ],
          ),
          _GroupTitle('Motion & feedback', tone: tone),
          _Group(
            tone: tone,
            children: const [SensoryPreferencesSection(embedded: true)],
          ),

          // ── 6. YOUR DATA ───────────────────────────────────────────────
          _GroupTitle('Your data', tone: tone),
          _Group(
            tone: tone,
            children: [
              _NavRow(
                tone: tone,
                dest: SettingsDestination.dataExport,
                onTap: SettingsDestination.dataExport.open,
              ),
              _InfoOrNavRow(
                tone: tone,
                icon: HugeIconsStroke.clean,
                title: 'Clear Cache',
                subtitle: 'Delete pictures saved on this phone',
                onTap: (context) async {
                  AzamanHaptics.nav();
                  final messenger = ScaffoldMessenger.of(context);
                  String message;
                  var cleared = true;
                  try {
                    // The storage it really freed, measured.
                    message = clearedWords(
                      await ref.read(clearSavedPicturesProvider)(),
                    );
                  } catch (e) {
                    cleared = false;
                    message = plainError(
                      e,
                      fallback: 'Could not clear the saved pictures.',
                    );
                  }
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(message),
                      backgroundColor: cleared ? colors.success : colors.danger,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.delete,
                isDestructive: true,
                onTap: SettingsDestination.delete.open,
              ),
            ],
          ),

          // ── 7. HELP ────────────────────────────────────────────────────
          _GroupTitle('Help', tone: tone),
          _Group(
            tone: tone,
            children: [
              _NavRow(
                tone: tone,
                dest: SettingsDestination.help,
                onTap: SettingsDestination.help.open,
              ),
              _NavRow(
                tone: tone,
                dest: SettingsDestination.labs,
                // Unknown until the saved choices are read: "—", never 0.
                trailingText: _labsLabel(labsEnabled),
                onTap: SettingsDestination.labs.open,
              ),
              _InfoOrNavRow(
                tone: tone,
                icon: HugeIconsStroke.informationCircle,
                title: 'About Azaman',
                subtitle: 'What you are using',
                onTap: (context) => showAboutDialog(
                  context: context,
                  applicationName: 'Azaman Protocol',
                  applicationVersion: version,
                  applicationIcon: Image.asset(
                    'assets/images/azaman_logo.png',
                    width: 40,
                    height: 40,
                    fit: BoxFit.contain,
                  ),
                  children: const [
                    Text(
                      'Your money, your people and your marketplace in one app.',
                    ),
                  ],
                ),
              ),
              _InfoOrNavRow(
                tone: tone,
                icon: HugeIconsStroke.shield01,
                title: 'Privacy policy',
                onTap: (context) =>
                    LegalLinks.open(context, LegalLinks.privacy),
              ),
              _InfoOrNavRow(
                tone: tone,
                icon: HugeIconsStroke.file01,
                title: 'Terms',
                onTap: (context) => LegalLinks.open(context, LegalLinks.terms),
              ),
              _InfoOrNavRow(
                tone: tone,
                icon: HugeIconsStroke.tag01,
                title: 'Version',
                trailingText: version,
              ),
            ],
          ),

          const SizedBox(height: 24),

          // ── DESTRUCTIVE ZONE ───────────────────────────────────────────
          Material(
            color: tone.lowerCard,
            shape: ContinuousRectangleBorder(
              borderRadius: const BorderRadius.all(Radius.circular(36)),
              side: BorderSide(color: colors.danger.withValues(alpha: 0.30)),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _confirmSignOut(context, ref, colors),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Text(
                      'Sign Out',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.danger,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Real KYC state chip: the same status the backend returns. Unverified
  /// renders no chip at all.
  static String? _kycChipLabel(KycStatus? status) {
    switch (status) {
      case KycStatus.verified:
        return 'Verified';
      case KycStatus.pending:
        return 'Pending';
      case KycStatus.rejected:
        return 'Action needed';
      default:
        return null;
    }
  }

  // A fixed option list is a Whisper surface: sized to content, no handle.
  Future<void> _pickFromList(
    BuildContext context,
    AzamanColors colors, {
    required String title,
    required List<String> options,
    required String current,
    required ValueChanged<String> onPicked,
  }) async {
    AzamanHaptics.toggle();
    final selected = await AzamanSheet.showWhisper<String>(
      context,
      builder: (ctx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 8),
            ...options.map((opt) {
              final isSelected = opt == current;
              return ListTile(
                onTap: () => Navigator.pop(ctx, opt),
                title: Text(
                  opt,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                trailing: isSelected
                    ? Icon(
                        HugeIconsStroke.checkmarkCircle02,
                        color: colors.accent,
                      )
                    : null,
              );
            }),
            const SizedBox(height: 12),
          ],
        );
      },
    );

    if (selected != null && selected != current) {
      onPicked(selected);
    }
  }

  Future<void> _confirmSignOut(
    BuildContext context,
    WidgetRef ref,
    AzamanColors colors,
  ) async {
    final confirm = await AzamanConfirmSheet.show(
      context,
      title: 'Sign Out',
      message:
          'Are you sure you want to sign out? You\'ll need to log back in to access your account.',
      confirmLabel: 'Sign Out',
      cancelLabel: 'Cancel',
      destructive: true,
      icon: HugeIconsStroke.logout01,
    );

    if (confirm == true && context.mounted) {
      // Wait for the session to end before the login page opens: a logout
      // still running behind it could tear down the next login.
      try {
        await ref.read(authProvider).logout();
      } catch (e) {
        debugPrint('[Settings] sign out failed: $e');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Could not sign out. Please try again.'),
              backgroundColor: colors.danger,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      // ONE NAVIGATION AUTHORITY: go() replaces the whole declarative stack,
      // so back can never return to the signed-in shell.
      if (context.mounted) context.go(AzRoutes.login);
    }
  }
}

String? _moneyLockLabel(MoneyAccessController c) =>
    c.isLocked ? 'Locked' : (c.canViewMoney ? 'Unlocked' : null);

String _labsLabel(int? enabled) =>
    enabled == null ? '—' : (enabled == 0 ? 'Off' : '$enabled on');

// =============================================================================
// ROW PRIMITIVES (private)
// =============================================================================

class _GroupTitle extends StatelessWidget {
  final String title;
  final AzTwoTone tone;
  const _GroupTitle(this.title, {super.key, required this.tone});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
        child: Text(
          title,
          style: TextStyle(
            color: tone.lowerSecondaryInk,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
          ),
        ),
      ),
    );
  }
}

/// Rows grouped on one soft squircle card in the card colour. No shadow.
class _Group extends StatelessWidget {
  final AzTwoTone tone;
  final List<Widget> children;
  const _Group({super.key, required this.tone, required this.children});

  @override
  Widget build(BuildContext context) {
    final divider = tone.lower.divider;
    return Material(
      color: tone.lowerCard,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 64, right: 18),
                child: Divider(height: 1, thickness: 0.5, color: divider),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// At large text sizes the value drops under the title instead of squeezing it.
bool _stackValue(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 21;

class _IconChip extends StatelessWidget {
  final AzamanColors colors;
  final IconData icon;
  final Color tint;
  const _IconChip({
    required this.colors,
    required this.icon,
    required this.tint,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: ShapeDecoration(
        color: tint.withValues(alpha: 0.10),
        shape: const ContinuousRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: tint, size: 20),
    );
  }
}

class _ValuePill extends StatelessWidget {
  final AzamanColors colors;
  final String text;
  const _ValuePill({required this.colors, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: ShapeDecoration(
        color: colors.textPrimary.withValues(alpha: 0.08),
        shape: const StadiumBorder(),
      ),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}

/// One row: icon chip, title, optional subtitle, optional value, and a
/// chevron only when the row goes somewhere.
class _RowShell extends StatelessWidget {
  final AzTwoTone tone;
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final bool isDestructive;
  final VoidCallback? onTap;

  const _RowShell({
    super.key,
    required this.tone,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.isDestructive = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = tone.lower;
    final titleColor = isDestructive ? colors.danger : colors.textPrimary;
    final tint = isDestructive ? colors.danger : colors.accent;
    final hasValue = trailingText != null && trailingText!.isNotEmpty;
    final stack = hasValue && _stackValue(context);
    final inlineValue = hasValue && !stack && subtitle != null;
    final titleText = Text(
      title,
      style: TextStyle(
        color: titleColor,
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
      ),
    );

    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            _IconChip(colors: colors, icon: icon, tint: tint),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (inlineValue)
                    // The value sits after the title and drops to its own
                    // line when it does not fit, so it never squeezes the
                    // title or the subtitle.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        titleText,
                        _ValuePill(colors: colors, text: trailingText!),
                      ],
                    )
                  else
                    titleText,
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        color: tone.lowerSecondaryInk,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                  if (stack) ...[
                    const SizedBox(height: 6),
                    _ValuePill(colors: colors, text: trailingText!),
                  ],
                ],
              ),
            ),
            if (hasValue && !stack && !inlineValue) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: _ValuePill(colors: colors, text: trailingText!),
              ),
            ],
            if (onTap != null) ...[
              const SizedBox(width: 8),
              Icon(
                HugeIconsStroke.arrowRight01,
                color: tone.lowerSecondaryInk,
                size: 16,
              ),
            ],
          ],
        ),
      ),
    );

    if (onTap == null) return body;
    return InkWell(onTap: onTap, child: body);
  }
}

/// A row that opens a [SettingsDestination].
class _NavRow extends StatelessWidget {
  final AzTwoTone tone;
  final SettingsDestination dest;
  final String? trailingText;
  final bool isDestructive;
  final void Function(BuildContext context) onTap;

  const _NavRow({
    required this.tone,
    required this.dest,
    required this.onTap,
    this.trailingText,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    return _RowShell(
      tone: tone,
      icon: dest.icon,
      title: dest.title,
      subtitle: dest.subtitle,
      trailingText: trailingText,
      isDestructive: isDestructive,
      onTap: () => onTap(context),
    );
  }
}

/// A row that either acts (when [onTap] is given) or only informs.
class _InfoOrNavRow extends StatelessWidget {
  final AzTwoTone tone;
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final void Function(BuildContext context)? onTap;

  const _InfoOrNavRow({
    required this.tone,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return _RowShell(
      tone: tone,
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailingText: trailingText,
      onTap: onTap == null ? null : () => onTap!(context),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final AzTwoTone tone;
  final IconData icon;
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ToggleRow({
    required this.tone,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = tone.lower;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Row(
          children: [
            _IconChip(colors: colors, icon: icon, tint: colors.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            AzToggle(
              value: value,
              colors: colors,
              semanticLabel: title,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Public row kit (the Profile page wears the same rows) ──────────────────

/// A group heading on the lower tone.
class AzRowGroupTitle extends _GroupTitle {
  const AzRowGroupTitle(super.title, {super.key, required super.tone});
}

/// Rows grouped on one soft squircle card.
class AzRowGroup extends _Group {
  const AzRowGroup({super.key, required super.tone, required super.children});
}

/// One row: icon chip, title, optional subtitle and value, chevron when it
/// goes somewhere.
class AzRow extends _RowShell {
  const AzRow({
    super.key,
    required super.tone,
    required super.icon,
    required super.title,
    super.subtitle,
    super.trailingText,
    super.onTap,
  });
}
