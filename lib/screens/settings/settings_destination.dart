import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/azaman_id/azaman_id_screen.dart';
import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/presence_preferences_provider.dart';
import 'package:azaman/providers/presence_session_controller.dart';
import 'package:azaman/rewards/rewards_screen.dart';
import 'package:azaman/screens/chat/starred_messages_screen.dart';
import 'package:azaman/screens/account_activity_screen.dart';
import 'package:azaman/screens/account_deactivation_screen.dart';
import 'package:azaman/screens/accounts_screen.dart';
import 'package:azaman/screens/blocked_people_screen.dart';
import 'package:azaman/screens/kyc_verification_screen.dart';
import 'package:azaman/screens/labs_screen.dart';
import 'package:azaman/screens/presence/nearby_preferences_screen.dart';
import 'package:azaman/screens/profile_screen.dart';
import 'package:azaman/screens/referral_screen.dart';
import 'package:azaman/screens/security_settings.dart';
import 'package:azaman/screens/settings/appearance_screen.dart';
import 'package:azaman/screens/settings/chats_screen.dart';
import 'package:azaman/screens/settings/choices/notification_choices.dart';
import 'package:azaman/screens/settings/choices/privacy_choices.dart';
import 'package:azaman/screens/settings/data_copy_screen.dart';
import 'package:azaman/screens/settings/kept_chats_screen.dart';
import 'package:azaman/screens/settings/notifications_screen.dart';
import 'package:azaman/screens/settings/privacy_screen.dart';
import 'package:azaman/screens/settings/security/azaman_pin_screen.dart';
import 'package:azaman/screens/settings/security/set_password_screen.dart';
import 'package:azaman/screens/settings/security/two_step_screen.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/screens/settings/work_card.dart';
import 'package:azaman/screens/settings/your_account_screen.dart';
import 'package:azaman/screens/close_friends_screen.dart';
import 'package:azaman/screens/support_screen.dart';
import 'package:azaman/services/legal_links.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/work/work_shell_screen.dart';

/// Every place and every switch Settings can lead to. One list feeds the rows
/// and the search, so a row and its search result can never point to different
/// places. [page] names the page a choice sits on, for the search result.
enum SettingsDestination {
  yourAccount(
    'Your account',
    'Phone, email, identity, your data',
    'profile me details',
  ),
  editProfile(
    'Edit profile',
    'Name, photo and bio',
    'profile name photo picture bio handle username',
    page: 'Your account',
  ),
  myQr(
    'My QR code',
    'Let someone scan it to add you',
    'qr code share handle azaman number scan',
    page: 'Your account',
  ),
  azamanId(
    'Azaman ID',
    'Your card, Seal and QR',
    'azaman id card seal verified number qr share link scan',
    page: 'Your account',
  ),
  phone(
    'Phone number',
    null,
    'mobile telephone contact number change',
    page: 'Your account',
  ),
  email('Email', null, 'mail address contact', page: 'Your account'),
  identity(
    'Identity check',
    'Confirms you are who you say you are',
    'kyc verify verification identity id verified ghana card',
    page: 'Your account',
  ),
  dataExport(
    'Copy of my data',
    'What Azaman holds about you, for you to keep',
    'export download copy privacy data file',
    page: 'Your account',
  ),
  delete(
    'Delete my account',
    'Ask for your account and data to be deleted',
    'deactivate remove close data',
    page: 'Your account',
  ),
  security(
    'Security',
    'Password, two-step, devices',
    'pin biometrics fingerprint face two-factor lock protect',
  ),
  password(
    'Password',
    'Change the password you sign in with',
    'change password credentials login',
    page: 'Security',
  ),
  twoStep(
    'Two-step sign-in',
    'A code from your authenticator app',
    '2fa two-factor authenticator code',
    page: 'Security',
  ),
  backupCodes(
    'Backup codes',
    'For when you do not have your authenticator',
    'recovery codes lost phone spare',
    page: 'Security',
  ),
  biometrics(
    'Fingerprint or face',
    'Opens your money before your PIN is asked',
    'biometric touch id face id unlock money lock',
    page: 'Security',
  ),
  pin(
    'Azaman PIN',
    'Opens your money when your finger or face will not do',
    'pin code payments set change forgot money lock',
    page: 'Security',
  ),
  moneyLock(
    'Money stays unlocked',
    'After you leave Azaman',
    'money lock hide balance unlock privacy time minutes leave app',
    page: 'Security',
  ),
  everyPayment(
    'Ask at every payment',
    'Even while your money is unlocked',
    'confirm payment biometric pin money lock',
    page: 'Security',
  ),
  devices(
    'Signed-in devices',
    'See where you are signed in and sign out',
    'sessions sign out remote logout phones',
    page: 'Security',
  ),
  activity(
    'Recent activity',
    'Sign-ins and changes to your account',
    'account activity sessions logins history log',
    page: 'Security',
  ),
  privacy(
    'Privacy',
    'Who can find you and what they see',
    'private hide visible see find people',
  ),
  findByPhone(
    'Find me by phone number',
    'People who know your number can find you',
    'discoverable contacts lookup number',
    page: 'Privacy',
  ),
  nearby(
    'Find shops around me',
    'Uses Bluetooth while the app is open',
    'nearby stores bluetooth presence visits',
    page: 'Privacy',
  ),
  blocked(
    'Blocked people',
    'See who you have blocked and unblock them',
    'block blocked unblock report privacy people',
    page: 'Privacy',
  ),
  friendRequests(
    'Friend requests',
    'Who can ask to be your friend',
    'add friend request strangers',
    page: 'Privacy',
  ),
  groupAdds(
    'Add me to groups',
    'Who can put you in a group chat',
    'group chats invite add',
    page: 'Privacy',
  ),
  lastSeen(
    'Last seen and online',
    'Who sees when you were here',
    'online status active hidden',
    page: 'Privacy',
  ),
  readMarks(
    'Read marks',
    'If off, you will not see theirs either',
    'read receipts blue ticks seen messages',
    page: 'Privacy',
  ),
  storyViewers(
    'My stories',
    'Who sees your stories',
    'story audience close friends hide',
    page: 'Privacy',
  ),
  closeFriends(
    'Close friends',
    'Choose who they are',
    'story audience list',
    page: 'Privacy',
  ),
  notifications(
    'Notifications',
    null,
    'alerts push messages text preview orders payments news work sounds '
        'tell me',
  ),
  quietHours(
    'Quiet hours',
    'Hold notifications back while you sleep',
    'do not disturb night silent mute sleep',
    page: 'Notifications',
  ),
  chats('Chats', null, 'messages conversations archived muted'),
  mutedChats(
    'Muted chats',
    'Chats that send no notifications',
    'silent unmute quiet conversation',
    page: 'Chats',
  ),
  archivedChats(
    'Archived chats',
    'Chats you put away',
    'archive hidden conversation',
    page: 'Chats',
  ),
  starred(
    'Starred messages',
    'What you kept to find again',
    'star saved kept favourite message find',
    page: 'Chats',
  ),
  theme(
    'Appearance and motion',
    null,
    'theme appearance dark light night mode match phone',
  ),
  cardColour(
    'Card colour',
    'Colours the lower half of every page',
    'color theme night blue green red plum',
    page: 'Appearance and motion',
  ),
  textSize(
    'Text size',
    null,
    'font bigger smaller large letters read',
    page: 'Appearance and motion',
  ),
  vibration(
    'Vibration',
    'A short tap when something responds',
    'haptics vibrate buzz feel',
    page: 'Appearance and motion',
  ),
  oneTapActions(
    'Open actions with one tap',
    'Instead of holding the Azaman button',
    'accessibility hold press launcher send request hand tremor touch',
    page: 'Appearance and motion',
  ),
  sounds(
    'Sounds',
    null,
    'sound effects noise quiet mute success',
    page: 'Appearance and motion',
  ),
  motion(
    'How much moves',
    null,
    'reduce motion animation effects glass still lite full battery',
    page: 'Appearance and motion',
  ),
  doodles(
    'Doodles',
    'The small drawings at the top of pages',
    'ambient drawings wallpaper pattern',
    page: 'Appearance and motion',
  ),
  storage(
    'Storage and data',
    null,
    'space memory cache clear pictures megabytes',
  ),
  clearPictures(
    'Clear saved pictures',
    'They load again when you open them',
    'space memory cache free delete photos',
    page: 'Storage and data',
  ),
  lessData(
    'Use less data',
    'Smaller pictures, and videos wait for a tap',
    'mobile data saver bundle cellular videos',
    page: 'Storage and data',
  ),
  chatPictures(
    'Pictures in chats',
    'Always, on Wi-Fi only, or when you tap',
    'photos auto download wifi mobile data',
    page: 'Storage and data',
  ),
  help(
    'Help and about',
    null,
    'help faq support contact questions write email problem bug about',
  ),
  reportProblem(
    'Report a problem',
    'Starts an email with your app version in it',
    'bug broken error crash wrong',
    page: 'Help and about',
  ),
  labs(
    'Early features',
    'Things we are still trying out',
    'labs experiments beta early',
    page: 'Help and about',
  ),
  privacyPolicy(
    'Privacy policy',
    null,
    'legal data law',
    page: 'Help and about',
  ),
  terms('Terms of service', null, 'legal rules law', page: 'Help and about'),
  licences(
    'Open-source licences',
    null,
    'licenses legal software credits',
    page: 'Help and about',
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
  workplace(
    'Workplace',
    'Shifts, team and pay',
    'work job shift staff employee team payroll',
  );

  const SettingsDestination(
    this.title,
    this.subtitle,
    this._keywords, {
    this.page,
  });

  final String title;
  final String? subtitle;
  final String _keywords;

  /// The page this choice sits on; null for a page of its own.
  final String? page;

  IconData get icon => switch (this) {
    yourAccount || editProfile => HugeIconsStroke.user,
    myQr => HugeIconsStroke.qrCode01,
    azamanId => HugeIconsStroke.identityCard,
    phone => HugeIconsStroke.call,
    email => HugeIconsStroke.mail01,
    identity => HugeIconsStroke.userIdVerification,
    dataExport => HugeIconsStroke.cloudDownload,
    delete => HugeIconsStroke.userRemove01,
    security => HugeIconsStroke.shield01,
    password => HugeIconsStroke.lockKey,
    twoStep => HugeIconsStroke.securityLock,
    backupCodes => HugeIconsStroke.key02,
    biometrics => HugeIconsStroke.fingerPrint,
    pin => HugeIconsStroke.key01,
    moneyLock => HugeIconsStroke.safe,
    everyPayment => HugeIconsStroke.squareLock01,
    devices => HugeIconsStroke.smartPhone01,
    activity => HugeIconsStroke.clock01,
    privacy => HugeIconsStroke.view,
    findByPhone => HugeIconsStroke.userSearch01,
    nearby => HugeIconsStroke.store01,
    blocked => HugeIconsStroke.userBlock01,
    friendRequests => HugeIconsStroke.userAdd01,
    groupAdds => HugeIconsStroke.userGroup,
    lastSeen => HugeIconsStroke.clock01,
    readMarks => HugeIconsStroke.tickDouble02,
    storyViewers => HugeIconsStroke.image01,
    closeFriends => HugeIconsStroke.userMultiple,
    notifications => HugeIconsStroke.notification01,
    quietHours => HugeIconsStroke.moon02,
    chats => HugeIconsStroke.bubbleChat,
    mutedChats => HugeIconsStroke.notificationOff01,
    archivedChats => HugeIconsStroke.archive02,
    starred => HugeIconsStroke.star,
    theme || cardColour => HugeIconsStroke.paintBoard,
    textSize => HugeIconsStroke.textFont,
    vibration => HugeIconsStroke.touch01,
    oneTapActions => HugeIconsStroke.tap01,
    sounds => HugeIconsStroke.volumeHigh,
    motion => HugeIconsStroke.sparkles,
    doodles => HugeIconsStroke.paintBrush01,
    storage => HugeIconsStroke.database,
    clearPictures => HugeIconsStroke.clean,
    lessData => HugeIconsStroke.cellularNetwork,
    chatPictures => HugeIconsStroke.bubbleChat,
    help => HugeIconsStroke.helpCircle,
    reportProblem => HugeIconsStroke.bug01,
    labs => HugeIconsStroke.labs,
    privacyPolicy => HugeIconsStroke.shield01,
    terms => HugeIconsStroke.file01,
    licences => HugeIconsStroke.sourceCode,
    refer => HugeIconsStroke.gift,
    rewards => HugeIconsStroke.giftCard,
    accounts => HugeIconsStroke.wallet01,
    workplace => HugeIconsStroke.briefcase01,
  };

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) ||
        (subtitle?.toLowerCase().contains(q) ?? false) ||
        _keywords.contains(q);
  }

  /// Whether a word of the title or of what people call it starts with
  /// [query]. For a search among other things, where "ama" must not bring up
  /// everything that says Azaman.
  bool isCalled(String query) {
    final q = query.trim().toLowerCase();
    return q.isNotEmpty && ' ${title.toLowerCase()} $_keywords'.contains(' $q');
  }

  void open(BuildContext context) {
    AzamanHaptics.nav();
    final Widget page;
    switch (this) {
      case privacyPolicy:
        LegalLinks.open(context, LegalLinks.privacy);
        return;
      case terms:
        LegalLinks.open(context, LegalLinks.terms);
        return;
      case workplace:
        openWorkMode(context);
        return;
      case yourAccount || email:
        page = const YourAccountScreen();
      case phone:
        context.push<bool>(AzRoutes.verifyPhone);
        return;
      case editProfile:
        page = const ProfileScreen();
      // The ID card holds the code, the number and the link to share.
      case myQr || azamanId:
        page = const AzamanIdScreen();
      case identity:
        page = const KycVerificationScreen();
      case delete:
        page = const AccountDeactivationScreen();
      case password:
        page = const PasswordPage();
      case activity:
        page = const AccountActivityScreen();
      case twoStep || backupCodes:
        page = const TwoStepScreen();
      case pin:
        page = const AzamanPinScreen();
      case dataExport:
        page = const DataCopyScreen();
      case security || biometrics || moneyLock || everyPayment || devices:
        page = SecuritySettingsScreen(openAt: this);
      case privacy ||
          findByPhone ||
          friendRequests ||
          groupAdds ||
          lastSeen ||
          readMarks ||
          storyViewers:
        page = const PrivacyScreen();
      case closeFriends:
        page = const CloseFriendsScreen();
      case notifications || quietHours:
        page = const NotificationsScreen();
      case chats:
        page = const ChatsScreen();
      case mutedChats:
        page = const KeptChatsScreen.muted();
      case archivedChats:
        page = const KeptChatsScreen.archived();
      case starred:
        page = const StarredMessagesScreen();
      case nearby:
        page = const NearbyPreferencesScreen();
      case blocked:
        page = const BlockedPeopleScreen();
      case theme ||
          cardColour ||
          textSize ||
          vibration ||
          oneTapActions ||
          sounds ||
          motion ||
          doodles:
        page = const AppearanceScreen();
      case storage || clearPictures || lessData || chatPictures:
        page = const StorageScreen();
      case help || reportProblem || licences:
        page = const SupportScreen(inApp: true);
      case labs:
        page = const LabsScreen();
      case refer:
        page = const ReferralScreen();
      case rewards:
        page = const RewardsScreen();
      case accounts:
        page = const AccountsScreen();
    }
    pushWithVerticalTransition(context, page);
  }
}

/// Whether nearby shops can be offered: the server has it on, or the person
/// turned it on and must be able to turn it off.
final nearbyShopsOfferedProvider = Provider<bool>(
  (ref) =>
      (ref.watch(presenceStatusProvider).valueOrNull?.enabled ?? false) ||
      ref.watch(presencePreferencesProvider).nearbyDiscovery,
);

/// The destinations that exist for this person now. The rows and the search
/// ask the same question.
final settingsOfferedProvider = Provider.autoDispose
    .family<bool, SettingsDestination>((ref, d) {
      switch (d) {
        // Launch edition: Accounts holds only waiting features.
        case SettingsDestination.accounts:
          return !ref.watch(accountsPageWaitsProvider);
        case SettingsDestination.rewards:
          return ref.watch(labEnabledProvider(LabIds.storeRewards));
        case SettingsDestination.nearby:
          return ref.watch(nearbyShopsOfferedProvider);
        // Choices of the server: offered once it said it has them.
        case SettingsDestination.friendRequests ||
            SettingsDestination.groupAdds ||
            SettingsDestination.lastSeen ||
            SettingsDestination.readMarks ||
            SettingsDestination.storyViewers ||
            SettingsDestination.closeFriends:
          return ref.watch(privacyChoicesProvider).value != null;
        case SettingsDestination.quietHours:
          return ref.watch(notificationChoicesProvider).value != null;
        case SettingsDestination.workplace:
          return ref.watch(workEntriesProvider).any((p) => !p.owner);
        default:
          return true;
      }
    });
