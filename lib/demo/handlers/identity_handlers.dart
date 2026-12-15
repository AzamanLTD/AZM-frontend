// =============================================================================
// AZAMAN — DEMO: AZAMAN ID
//
//   GET /users/profile            the member's own card (name, number, since)
//   PUT /users/discoverable       { enabled } -> { discoverable }
//   GET /users/lookup/:number     who owns a scanned or typed Azaman number
//
// The discoverable choice is kept by this "server" and read back on the next
// open. A number that is the member's own is refused the way the real server
// refuses it, and one nobody owns is "not found".
// =============================================================================

import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';

const String kDemoOwnAzamanId = 'AZM-000123456';

/// People a scan or a typed number can find, besides the member.
const Map<String, Map<String, String>> kDemoDirectory = {
  'AZM-000234567': {'displayName': 'Bella Owusu', 'username': 'Bella'},
  'AZM-000345678': {'displayName': 'Lamar Addo', 'username': 'Lamar'},
  'AZM-000456789': {'displayName': 'Ibrahim Sule', 'username': 'Ibrah'},
  'AZM-000567890': {'displayName': 'Efua Mensah', 'username': 'efua_m'},
};

DemoReply? identityHandler(DemoCall call) {
  final bucket = DemoState.instance.bucket('identity');
  final path = call.path;

  if (call.method == 'GET' && path == '/users/profile') {
    final base = Map<String, dynamic>.from(
      DemoSeedData.userProfile()['data'] as Map,
    );
    base['kycStatus'] = DemoWallet.current.kyc.wire;
    base['displayName'] = 'Kwame Mensah';
    base['memberSince'] = '2025-03-14T09:00:00.000Z';
    base['discoverable'] = bucket['discoverable'] ?? true;
    return DemoReply.ok({'success': true, 'data': base});
  }

  if (call.method == 'PUT' && path == '/users/discoverable') {
    final enabled = call.body['enabled'];
    if (enabled is! bool) {
      return DemoReply.error(400, 'Say on or off.', code: 'INVALID_BODY');
    }
    bucket['discoverable'] = enabled;
    return DemoReply.ok({
      'success': true,
      'data': {'discoverable': enabled},
    });
  }

  if (call.method == 'GET' && path.startsWith('/users/lookup/')) {
    final raw = Uri.decodeComponent(path.substring('/users/lookup/'.length));
    final number = normalizeAzamanNumber(raw);
    if (number == null) {
      return DemoReply.error(
        400,
        'That is not an Azaman number.',
        code: 'INVALID_AZAMAN_ID',
      );
    }
    if (number == kDemoOwnAzamanId) {
      return DemoReply.error(
        400,
        'That is your own number.',
        code: 'AZAMAN_ID_SELF',
      );
    }
    final person = kDemoDirectory[number];
    if (person == null) {
      return DemoReply.error(
        404,
        'Nobody has that number.',
        code: 'USER_NOT_FOUND',
      );
    }
    return DemoReply.ok({
      'success': true,
      'data': {'azamanId': number, ...person},
    });
  }
  return null;
}
