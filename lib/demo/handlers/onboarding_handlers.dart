// =============================================================================
// AZAMAN — DEMO: THE CONVERSATIONAL SIGN-UP (WELCOME)
//
// The calls the welcome conversation makes, answered the way the real server
// answers them:
//
//   GET  /handles/check?handle=    AVAILABLE | TAKEN (+ suggestions) | INVALID
//   POST /handles/hold             a 5-minute hold on a name, 409 if taken
//   POST /auth/register            creates the account only with a live hold
//   PUT  /users/onboarding         one answer at a time
//   GET  /users/onboarding         where the person got to
//   POST /referrals/apply          a referral code
//   POST /users/onboarding/complete
//
// A name is "free" only until the server says it is held for someone else; the
// account exists only after /auth/register answers. The demo member is already
// set up, so GET /users/onboarding says "completed" until this session has made
// a new account through the conversation.
//
// Names that are taken: Pyrax, Bella, Lamar, Ibrah, Alfred, adwoa_boateng,
// kofi, ama. Reserved: azaman, admin, support. Codes: BELLA10 works, EXPIRED1
// is past its window, YOURS is the member's own, anything else is unknown, and
// the sixth try in a row is "too many tries".
// =============================================================================

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

const Set<String> _taken = {
  'pyrax',
  'bella',
  'lamar',
  'ibrah',
  'alfred',
  'adwoa_boateng',
  'kofi',
  'ama',
};
const Set<String> _reserved = {'azaman', 'admin', 'support'};

/// How long a name is held, and how many referral tries are allowed in a row.
class DemoOnboardingRules {
  static Duration hold = const Duration(minutes: 5);
  static int referralTries = 5;
}

class _Hold {
  _Hold(this.id, this.handle, this.expiresAt);
  final String id;
  final String handle;
  final DateTime expiresAt;
}

class DemoOnboarding {
  static DemoOnboarding get current {
    final b = DemoState.instance.bucket('onboarding');
    return (b['state'] ??= DemoOnboarding()) as DemoOnboarding;
  }

  final Map<String, _Hold> _holds = {};
  final Map<String, dynamic> answers = {};
  bool opened = false;
  bool completed = true;
  int referralTries = 0;
  int _seq = 0;
  String nextHold() => 'hold-demo-${++_seq}';
}

/// null when [h] is acceptable, else the reason the server gives.
String? _invalid(String h) {
  if (h.length < 3) return 'TOO_SHORT';
  if (h.length > 20) return 'TOO_LONG';
  if (!RegExp(r'^[a-z0-9_.]+$').hasMatch(h)) return 'BAD_CHARACTER';
  if (_reserved.contains(h)) return 'RESERVED';
  return null;
}

List<String> _suggest(String h) {
  final out = <String>[];
  for (final tail in ['_gh', '1', '_acc', '2']) {
    final c = '$h$tail';
    if (c.length <= 20 && !_taken.contains(c)) out.add(c);
    if (out.length == 3) break;
  }
  return out;
}

DemoReply? onboardingHandler(DemoCall call) {
  final path = call.path;
  final st = DemoOnboarding.current;

  if (call.method == 'GET' && path == '/handles/check') {
    final h = (call.query['handle'] ?? '').trim().toLowerCase();
    final bad = _invalid(h);
    if (bad != null) {
      return DemoReply.ok({
        'success': true,
        'status': 'INVALID',
        'reason': bad,
      });
    }
    if (_taken.contains(h)) {
      return DemoReply.ok({
        'success': true,
        'status': 'TAKEN',
        'suggestions': _suggest(h),
      });
    }
    return const DemoReply.ok({'success': true, 'status': 'AVAILABLE'});
  }

  if (call.method == 'POST' && path == '/handles/hold') {
    final h = '${call.body['handle'] ?? ''}'.trim().toLowerCase();
    if (_invalid(h) != null || _taken.contains(h)) {
      return DemoReply.error(
        409,
        'That name was just taken. Pick another.',
        code: 'HANDLE_TAKEN',
      );
    }
    final hold = _Hold(
      st.nextHold(),
      h,
      DateTime.now().add(DemoOnboardingRules.hold),
    );
    st._holds[hold.id] = hold;
    return DemoReply.ok({
      'success': true,
      'held': true,
      'holdId': hold.id,
      'expiresAt': hold.expiresAt.toUtc().toIso8601String(),
    });
  }

  if (call.method == 'POST' && path == '/auth/register') {
    final handle =
        call.body['automaticHandle'] == true && call.body['username'] == null
        ? DemoSeedData.demoUsername.toLowerCase()
        : '${call.body['username'] ?? ''}'.trim().toLowerCase();
    final email = '${call.body['email'] ?? ''}'.trim().toLowerCase();
    final password = '${call.body['password'] ?? ''}';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email)) {
      return DemoReply.error(
        400,
        'Check your email address.',
        code: 'INVALID_EMAIL',
      );
    }
    if (password.length < 8) {
      return DemoReply.error(
        400,
        'Use at least 8 characters for your password.',
        code: 'WEAK_PASSWORD',
      );
    }
    if (email == 'taken@example.com' || email == 'pyrax@demo.azaman.app') {
      return DemoReply.error(
        409,
        'That email already has an account. Try signing in.',
        code: 'EMAIL_TAKEN',
      );
    }
    final holdId = call.body['handleHoldId']?.toString();
    if (holdId != null) {
      final hold = st._holds[holdId];
      if (hold == null ||
          hold.handle != handle ||
          !hold.expiresAt.isAfter(DateTime.now())) {
        return DemoReply.error(
          409,
          'Your hold on that name ran out. Pick it again.',
          code: 'HANDLE_HOLD_EXPIRED',
        );
      }
      st._holds.remove(holdId);
    } else if (call.body['automaticHandle'] != true &&
        (_invalid(handle) != null || _taken.contains(handle))) {
      return DemoReply.error(
        409,
        'That name is not available.',
        code: 'HANDLE_TAKEN',
      );
    }
    st
      ..opened = true
      ..completed = false
      ..answers.clear()
      ..referralTries = 0;
    final user = Map<String, dynamic>.from(DemoSeedData.authMe()['user'] as Map)
      ..['username'] = handle
      ..['email'] = email;
    return DemoReply.created({
      'success': true,
      'accessToken': DemoSeedData.demoToken,
      'refreshToken': 'demo-refresh-not-real',
      'user': user,
    });
  }

  if (path == '/users/onboarding') {
    if (call.method == 'GET') {
      return DemoReply.ok({
        'success': true,
        'data': {'completed': st.completed, 'answers': st.answers},
      });
    }
    if (call.method == 'PUT') {
      final body = call.body;
      if (body.containsKey('howHeard')) {
        const ok = {
          'FRIEND_OR_FAMILY',
          'CREATOR',
          'BUSINESS',
          'SOCIAL_AD',
          'MEDIA_OR_EVENT',
          'OTHER',
          'NO_ANSWER',
        };
        if (!ok.contains('${body['howHeard']}')) {
          return DemoReply.error(
            400,
            'Choose one of the answers.',
            code: 'INVALID_ANSWER',
          );
        }
      }
      final interests = body['interests'];
      if (interests != null &&
          (interests is! List ||
              interests.any(
                (v) => !const {
                  'EAT',
                  'SHOP',
                  'STAY',
                  'RIDE',
                  'FUEL',
                }.contains('$v'.toUpperCase()),
              ))) {
        return DemoReply.error(
          400,
          'Choose from Eat, Shop, Stay, Ride or Fuel.',
          code: 'INVALID_ANSWER',
        );
      }
      st.answers.addAll(body);
      return DemoReply.ok({
        'success': true,
        'data': {'answers': st.answers, 'ignored': <String>[]},
      });
    }
  }

  if (call.method == 'POST' && path == '/referrals/apply') {
    st.referralTries += 1;
    if (st.referralTries > DemoOnboardingRules.referralTries) {
      return DemoReply.error(
        429,
        'Too many tries. Wait a little and try again.',
        code: 'RATE_LIMITED',
      );
    }
    final code = '${call.body['code'] ?? ''}'.trim().toUpperCase();
    switch (code) {
      case 'BELLA10':
        st.referralTries = 0;
        return const DemoReply.ok({
          'success': true,
          'referrer': {'username': 'Bella'},
        });
      case 'EXPIRED1':
        return DemoReply.error(
          409,
          'That code can only be used in your first days.',
          code: 'WINDOW_CLOSED',
        );
      case 'YOURS':
        return DemoReply.error(
          409,
          'You cannot use your own code.',
          code: 'CODE_NOT_USABLE',
        );
    }
    return DemoReply.error(
      404,
      'We do not know that code.',
      code: 'UNKNOWN_CODE',
    );
  }

  if (call.method == 'POST' && path == '/users/onboarding/complete') {
    st.completed = true;
    st.answers.addAll(call.body);
    return const DemoReply.ok({'success': true});
  }

  return null;
}
