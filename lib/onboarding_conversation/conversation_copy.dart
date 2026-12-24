// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: WORDS
//
// Every line the conversation says, in one place so they can move to resource
// files for localisation later. Voice: warm, short, plain. One idea per line.
// Never "Oops". Errors say what happened and what to do.
// =============================================================================

import 'package:azaman/onboarding_conversation/conversation_models.dart';

abstract final class ConversationCopy {
  static List<String> sayHandle() => const [
    'Akwaaba.',
    'Welcome to Azaman.',
    'What should we call you?',
  ];
  static const String handleHint =
      'This becomes your @handle. People find you with it.';

  static List<String> saySignIn(String handle) => [
    '@$handle is yours to keep.',
    'How would you like to sign in?',
  ];
  static const String signInHint = 'We hold your name for 10 minutes.';

  static List<String> sayCelebration(String? handle) => [
    "You're in, @${handle ?? '—'}.",
    'Nice to meet you.',
  ];

  static const String accessIntro = "Here's what's open to you.";
  static const Map<Vertical, String> accessLines = {
    Vertical.eat: 'Order from kitchens near you.',
    Vertical.shop: 'Shop from stores you follow.',
    Vertical.stay: 'Book a room.',
    Vertical.ride: 'Get a seat.',
    Vertical.fuel: 'Fill up and pay.',
  };
  static const List<String> accessClosing = [
    'Pay in cedis, with mobile money.',
    'Chat, rewards and your Azaman ID.',
  ];

  static const List<String> saySource = [
    'One quick thing.',
    'How did you hear about Azaman?',
  ];
  static const String sourceHint =
      'It helps us thank the right people. You can skip this.';

  static const List<String> sayReferral = [
    'Lovely. Do you have their code?',
    "It's fine if not. You can add it within 7 days.",
  ];

  static const List<String> sayInterests = [
    'What will you use first?',
    'Pick as many as you like.',
  ];
  static const String interestsHint = "We'll show those first on Home.";

  static const List<String> sayCity = [
    'Where are you mostly?',
    'So we can show places close to you.',
  ];

  // Permissions: each one says why, in one line, and "Not now" is always there.
  static const List<String> sayNotifications = [
    'Want a nudge when your order is on its way?',
  ];
  static const String notificationsHint =
      'Only about your orders and chats. You can change this in Settings.';
  static const List<String> sayContacts = [
    'Find friends already on Azaman?',
    'Choose one person and we check only them.',
  ];
  static const String contactsHint =
      'We match phone numbers only. Names and emails are never sent.';
  static const String notNow = 'Not now';
  static const String notificationsOn = 'Notifications on';
  static const String chooseContact = 'Choose';
  static const String contactsAllowed = 'Choose a contact';
  static const String contactsLater =
      'No problem. You can find friends any time from Chats.';
  static const String contactHasNoNumber =
      'That contact has no phone number we can check.';
  static const String permissionLater =
      'No problem. You can turn it on later in Settings.';
  static String friendsFound(int n) => n == 0
      ? 'We could not find that person on Azaman.'
      : (n == 1
            ? '1 of your contacts is already on Azaman.'
            : '$n of your contacts are already on Azaman.');
  static const String contactsUnknown =
      'We could not count your friends just now.';
  static const String lookupFailed = "We couldn't look just now.";

  // Resume.
  static const String welcomeBack = 'Welcome back.';
  static const String resumeOffline =
      "No connection. We can't check where you were yet.";
  static const String signedOut =
      'You were signed out. Start again to carry on.';
  static const String codeAdded = 'Code added';

  static const List<String> sayKyc = [
    "Last thing, and it's your choice.",
    'Verifying lifts your limits and unlocks selling and payouts.',
    'You can use Azaman now and verify whenever you like.',
  ];

  static List<String> sayDone(String? handle) => [
    "All set, @${handle ?? '—'}.",
    "Let's go.",
  ];

  // Notices ------------------------------------------------------------------
  static const String offline = 'No connection. Your answer is still here.';
  static const String serverTrouble =
      'Something went wrong on our side. Try again.';
  static const String rateLimited = 'One moment, then try again.';
  static const String couldNotFinish = "Couldn't finish. Try again.";
  static const String justTaken =
      'Someone just took it. Here are some close ones.';
  static const String holdLost =
      'Your name was not held in time. Pick it again.';

  static String unavailable(String what) =>
      "We can't do that yet ($what). Nothing was saved.";

  // Handle status chip -------------------------------------------------------
  static String handleFree(String h) => '@$h is free';
  static String handleTaken(String h) => '@$h is taken';
  static const String handleChecking = 'Checking';
  static const String handleOffline = "Can't check without a connection";
  static const String handleRateLimited = 'One moment, then try again';
  static const String handleUnavailable = "Name checks aren't available yet";
  static const String handleFailed = "We couldn't check that name";

  // Referral status ----------------------------------------------------------
  static String referralAccepted(String? referrer) =>
      'Code accepted. You were invited by @${referrer ?? '—'}.';
  static const String referralUnknown =
      "We don't know that code. Check it with the person who sent it.";
  static const String referralCannotUse =
      "This code can't be used on your account.";
  static const String referralTooMany = 'Too many tries. Try again later.';
  static const String referralFormat =
      'A code or username has 3 to 30 letters, numbers or underscores.';
}

/// The password rule as the server has it today: 8 or more characters, an
/// upper-case letter and a digit.
abstract final class PasswordRules {
  static bool longEnough(String p) => p.length >= 8;
  static bool hasUpper(String p) => p.contains(RegExp(r'[A-Z]'));
  static bool hasDigit(String p) => p.contains(RegExp(r'[0-9]'));
  static bool ok(String p) => longEnough(p) && hasUpper(p) && hasDigit(p);
}

abstract final class EmailRules {
  static final RegExp _shape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static bool looksValid(String e) => _shape.hasMatch(e.trim());
}
