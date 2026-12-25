// =============================================================================
// AZAMAN — DEMO: LAUNCH EDITION AND EARLY ACCESS
//
// The same two contracts the real server keeps:
//
//   GET  /config/launch-edition  { success, launchEdition, lockedFeatures[],
//                                  moneyPhase }
//   POST /early-access           { feature } -> 201 (new) / 200 (alreadyJoined)
//   GET  /early-access/mine      { success, features[] }
//
// Developer options flips [DemoState.launchEdition]; the app then reads the new
// answer through its normal sync, exactly as it would after an admin change.
// A sign-up is stored only here, and only once this "server" has said so.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';

DemoReply? launchHandler(DemoCall call) {
  final state = DemoState.instance;

  if (call.method == 'GET' && call.path == '/config/launch-edition') {
    final on = state.launchEdition;
    return DemoReply.ok({
      'success': true,
      'launchEdition': on,
      'lockedFeatures': on
          ? [for (final f in LaunchFeature.values) f.wire]
          : <String>[],
      'moneyPhase': MoneyPhase.records.wire,
    });
  }

  if (call.method == 'GET' && call.path == '/early-access/mine') {
    return DemoReply.ok({
      'success': true,
      'features': state.earlyAccessJoined.toList()..sort(),
    });
  }

  if (call.method == 'POST' && call.path == '/early-access') {
    final feature = LaunchFeature.byWire(call.body['feature']?.toString());
    if (feature == null) {
      return DemoReply.error(
        400,
        'That feature is not on the list.',
        code: 'INVALID_FEATURE',
      );
    }
    // A member who is not signed in gives one email or phone number; the
    // server turns down one it cannot use before anything is saved.
    final email = call.body['email']?.toString();
    final phone = call.body['phone']?.toString();
    if (email != null &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email)) {
      return DemoReply.error(400, 'Check your email.', code: 'INVALID_EMAIL');
    }
    if (phone != null && !RegExp(r'^\+?\d{7,15}$').hasMatch(phone)) {
      return DemoReply.error(
        400,
        'Check your phone number.',
        code: 'INVALID_PHONE',
      );
    }
    final already = !state.earlyAccessJoined.add(feature.wire);
    return already
        ? const DemoReply.ok({'success': true, 'alreadyJoined': true})
        : const DemoReply.created({'success': true, 'alreadyJoined': false});
  }

  return null;
}
