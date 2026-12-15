// =============================================================================
// AZAMAN — DEMO: STAMP CARDS (LOYALTY) AND THE WALLET PASS
//
//   GET  /loyalty/business/:id/programs      a business's stamp programme
//   GET  /loyalty/me/cards                   the member's cards
//   POST /loyalty/me/programs/:id/redeem     use a full card
//   POST /wallet-pass/loyalty/:cardId        the pass for a card
//
// Three programmes (Chef Abby's, Mama Titi's Kitchen, Mr. Price). A finished
// order at one of them adds a stamp (see DemoRewards.redeemFor). A card that is
// not full is refused the way the server refuses it; redeeming takes the
// stamps off and counts the reward.
// =============================================================================

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

class _Program {
  _Program(
    this.id,
    this.bizId,
    this.profile,
    this.name,
    this.type,
    this.required,
    this.reward,
    this.color,
    this.stamps,
  );
  final String id;
  final String bizId;
  final String profile;
  final String name;
  final String type;
  final int required;
  final String reward;
  final String color;
  int stamps;
  int redeemed = 0;
}

class DemoLoyalty {
  DemoLoyalty._() {
    programs = [
      _Program(
        'lp-1',
        DemoMarketplaceSeed.restaurantBizId,
        'restaurant-001',
        "Chef Abby's Stamp Card",
        'STAMP',
        8,
        'A free jollof plate',
        '#E8A317',
        5,
      ),
      _Program(
        'lp-2',
        DemoMarketplaceSeed.restaurant2BizId,
        'restaurant-002',
        "Mama Titi's Kitchen Card",
        'STAMP',
        6,
        'Free kelewele with any meal',
        '#C0392B',
        2,
      ),
      _Program(
        'lp-3',
        DemoMarketplaceSeed.retailBizId,
        'retail-001',
        'Mr. Price Shopper Card',
        'STAMP',
        10,
        'GH₵30 off your next basket',
        '#1F6FEB',
        7,
      ),
    ];
  }

  late final List<_Program> programs;

  static DemoLoyalty get current {
    final b = DemoState.instance.bucket('loyalty');
    return (b['loyalty'] ??= DemoLoyalty._()) as DemoLoyalty;
  }

  /// One more stamp for a finished order at [bizId]; a full card stays full.
  static void stamp(String bizId) {
    for (final p in current.programs) {
      if (p.bizId == bizId && p.stamps < p.required) p.stamps++;
    }
  }

  _Program? byId(String id) => programs.where((p) => p.id == id).firstOrNull;

  _Program? forBusiness(String id) =>
      programs.where((p) => p.bizId == id || p.profile == id).firstOrNull;

  Map<String, dynamic> programJson(_Program p) {
    final biz =
        DemoMarketplaceSeed.getBusinessByBizId(p.bizId)['business'] as Map;
    return {
      'id': p.id,
      'businessProfileId': p.profile,
      'name': p.name,
      'type': p.type,
      'stampsRequired': p.required,
      'rewardDescription': p.reward,
      'validityDays': 180,
      'isActive': true,
      'cardColor': p.color,
      'businessProfile': {
        'businessName': biz['businessName'],
        'logoUrl': biz['logoUrl'],
      },
    };
  }
}

DemoReply? loyaltyHandler(DemoCall call) {
  final path = call.path;
  final l = DemoLoyalty.current;

  final progs = RegExp(
    r'^/loyalty/business/([^/]+)/programs$',
  ).firstMatch(path);
  if (call.method == 'GET' && progs != null) {
    final p = l.forBusiness(progs.group(1)!);
    return DemoReply.ok({
      'success': true,
      'data': [if (p != null) l.programJson(p)],
    });
  }

  if (call.method == 'GET' && path == '/loyalty/me/cards') {
    return DemoReply.ok({
      'success': true,
      'data': [
        for (final p in l.programs)
          {
            'id': 'card-${p.id}',
            'loyaltyProgramId': p.id,
            'stampsCollected': p.stamps,
            'pointsBalance': null,
            'totalRewardsRedeemed': p.redeemed,
            'currentTier': null,
            'loyaltyProgram': l.programJson(p),
          },
      ],
    });
  }

  final redeem = RegExp(
    r'^/loyalty/me/programs/([^/]+)/redeem$',
  ).firstMatch(path);
  if (call.method == 'POST' && redeem != null) {
    final p = l.byId(redeem.group(1)!);
    if (p == null) return null;
    if (p.stamps < p.required) {
      return DemoReply.error(
        400,
        'This card is not full yet.',
        code: 'NOT_ENOUGH_STAMPS',
      );
    }
    p.stamps -= p.required;
    p.redeemed++;
    DemoState.instance.poke();
    return DemoReply.ok({
      'success': true,
      'data': {'reward': p.reward},
    });
  }

  final pass = RegExp(r'^/wallet-pass/loyalty/([^/]+)$').firstMatch(path);
  if (call.method == 'POST' && pass != null) {
    final id = pass.group(1)!.replaceFirst('card-', '');
    final p = l.byId(id);
    if (p == null) return null;
    return DemoReply.ok({
      'success': true,
      'pass': {
        'logoText': 'AZAMAN',
        'description': p.name,
        'backgroundColor': p.color,
        'foregroundColor': '#FFFFFF',
        'labelColor': '#FFFFFFB3',
        'storeCard': {
          'primaryFields': [
            {'label': 'STAMPS', 'value': '${p.stamps} / ${p.required}'},
          ],
          'secondaryFields': [
            {'label': 'REWARD', 'value': p.reward},
          ],
          'auxiliaryFields': [
            {'label': 'REWARDS USED', 'value': '${p.redeemed}'},
          ],
        },
        'barcode': {'message': 'azaman:loyalty:${p.id}', 'format': 'QR'},
      },
    });
  }

  return null;
}
