// =============================================================================
// AZAMAN — DEMO: SUSU
//
// The Susu routes the app calls, answered from a session that remembers:
//
//   GET  /susu/me                      the member's groups
//   POST /susu                         create (CONFIGURING, invites sent)
//   GET  /susu/:id  /members  /cycles  the group, its roster and its schedule
//   GET  /susu/:id/contract            the liability contract, pinned
//   POST /susu/:id/contract/accept     the member agrees (409 on a wrong hash)
//   POST /susu/:id/invites             one more invite
//   POST /susu/:id/cancel              ends a group still being set up
//   POST /susu/:id/auto-retain
//   GET  /susu/invites/preview/:token  POST .../:token/redeem, .../:id/decline
//
// A new group is not active because the screen says so. It becomes ACTIVE only
// once the member has accepted the contract and every friend or phone invite
// has been answered by its person (they answer on their own clock). A number
// ending in 0 declines, so the replacement-slot path can be walked.
// Contributions are not a call the member makes: they follow the schedule, so
// nothing here moves the wallet.
// =============================================================================

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

const String _me = 'Pyrax';
const int _meId = 1;

const Map<int, String> _people = {
  2: 'Bella',
  3: 'Lamar',
  4: 'Ibrah',
  5: 'Alfred',
  6: 'adwoa_boateng',
};

const String _contractVersion = 'v1.0';
const String _contractHash = 'demo-contract-hash';

class _Member {
  _Member(this.id, this.name, {this.status = 'ACTIVE', this.role = 'MEMBER'});
  final int id;
  final String name;
  String status;
  final String role;
  int? slot;
  bool autoRetain = false;

  Map<String, dynamic> toJson() => {
    'susuMemberId': 'sm-$id',
    'userId': id,
    'displayName': name,
    'avatar': DemoSeedData.avatarFor(name),
    'cycleSlot': slot,
    'status': status,
    'role': role,
    'autoRetainNextCycle': autoRetain,
  };
}

class _Invite {
  _Invite({
    required this.id,
    required this.channel,
    required this.createdAt,
    this.userId,
    this.phone,
    this.token,
    this.status = 'PENDING',
  });

  final String id;
  final String channel;
  DateTime createdAt;
  final int? userId;
  final String? phone;
  final String? token;
  String status;

  /// When the invited person answers. A link is answered only by someone
  /// opening it, which the demo does not do on its own.
  DateTime? get answersAt => channel == 'LINK'
      ? null
      : createdAt.add(Duration(seconds: channel == 'FRIEND' ? 12 : 25));

  /// Test and demo seam: lets time pass for this invitation.
  void moveBack(Duration by) => createdAt = createdAt.subtract(by);

  bool get declines => channel == 'PHONE' && (phone ?? '').endsWith('0');

  Map<String, dynamic> toJson() => {
    'id': id,
    'channel': channel,
    'status': status,
    'expiresAt': createdAt
        .add(const Duration(days: 7))
        .toUtc()
        .toIso8601String(),
    if (token != null) 'token': token,
    if (userId != null) 'inviteeUserId': userId,
    if (phone != null) 'inviteePhone': phone,
  };
}

class DemoSusu {
  DemoSusu({
    required this.id,
    required this.name,
    required this.contribution,
    required this.frequency,
    required this.createdAt,
    this.status = 'CONFIGURING',
    this.mine = true,
    this.inviterName = _me,
  });

  final String id;
  final String name;
  final double contribution;
  final String frequency;
  final DateTime createdAt;
  final bool mine;
  final String inviterName;
  String status;
  DateTime? activatedAt;
  final List<_Member> members = [];
  final List<_Invite> invites = [];
  List<Map<String, dynamic>> cycles = [];

  _Member get me => members.firstWhere((m) => m.id == _meId);

  Duration get _gap => switch (frequency) {
    'DAILY' => const Duration(days: 1),
    'BIWEEKLY' => const Duration(days: 14),
    'MONTHLY' => const Duration(days: 30),
    _ => const Duration(days: 7),
  };

  /// Lets the invited people answer when their time has come, and turns the
  /// group ACTIVE once everyone has. Called on every read.
  void settle() {
    if (status != 'CONFIGURING') return;
    final now = DateTime.now();
    for (final inv in invites) {
      final at = inv.answersAt;
      if (inv.status != 'PENDING' || at == null || now.isBefore(at)) continue;
      if (inv.declines) {
        inv.status = 'DECLINED';
        continue;
      }
      inv.status = 'ACCEPTED';
      final id = inv.userId ?? 100 + invites.indexOf(inv);
      members.add(
        _Member(id, _people[id] ?? 'Kwame ${inv.phone ?? ''}'.trim()),
      );
    }
    final waiting = invites.any(
      (i) => i.status == 'PENDING' && i.channel != 'LINK',
    );
    final active = members.where((m) => m.status == 'ACTIVE').length;
    if (members.any((m) => m.id == _meId && m.status == 'ACTIVE') &&
        !waiting &&
        active >= 2)
      _activate(now);
  }

  void _activate(DateTime now) {
    status = 'ACTIVE';
    activatedAt = now;
    final ready = members.where((m) => m.status == 'ACTIVE').toList();
    for (var i = 0; i < ready.length; i++) {
      ready[i].slot = i + 1;
    }
    cycles = [
      for (var i = 0; i < ready.length; i++)
        {
          'id': 'sc-$id-${i + 1}',
          'cycleNumber': i + 1,
          'scheduledRunAt': now.add(_gap * (i + 1)).toUtc().toIso8601String(),
          'status': i == 0 ? 'COLLECTING' : 'PENDING',
          'payoutUserId': ready[i].id,
        },
    ];
  }

  int get totalCycles =>
      status == 'ACTIVE' ? cycles.length : members.length.clamp(2, 99);

  Map<String, dynamic> detail() => {
    'id': id,
    'name': name,
    'status': status,
    'contributionUsdc': contribution,
    'frequency': frequency,
    'totalCycles': totalCycles,
    'contractVersion': _contractVersion,
    'contractHash': _contractHash,
    if (activatedAt != null)
      'activatedAt': activatedAt!.toUtc().toIso8601String(),
    'initiator': {'id': mine ? _meId : 3, 'displayName': inviterName},
    'members': [for (final m in members) m.toJson()],
    'cycles': cycles,
  };

  Map<String, dynamic> summary() {
    final next = cycles.isEmpty
        ? null
        : cycles.firstWhere(
            (c) => c['status'] != 'PAID_OUT',
            orElse: () => cycles.last,
          );
    return {
      'id': id,
      'name': name,
      'status': status,
      'contributionUsdc': contribution,
      'frequency': frequency,
      'totalCycles': totalCycles,
      if (activatedAt != null)
        'activatedAt': activatedAt!.toUtc().toIso8601String(),
      'me': me.toJson(),
      if (next != null)
        'nextCycle': {...next, 'isMe': next['payoutUserId'] == _meId},
    };
  }
}

class DemoSusus {
  DemoSusus() {
    // The group the rest of the demo already shows: four people, cycle 2 of 4.
    final now = DateTime.now();
    final s = DemoSusu(
      id: 'susu-1',
      name: 'Susu Circle - August',
      contribution: 200,
      frequency: 'WEEKLY',
      createdAt: now.subtract(const Duration(days: 24)),
      status: 'ACTIVE',
    )..activatedAt = now.subtract(const Duration(days: 21));
    s.members.addAll([
      _Member(_meId, _me, role: 'ADMIN')..slot = 3,
      _Member(3, 'Lamar')..slot = 2,
      _Member(5, 'Alfred')..slot = 4,
      _Member(6, 'adwoa_boateng')..slot = 1,
    ]);
    s.cycles = [
      {
        'id': 'sc-1',
        'cycleNumber': 1,
        'scheduledRunAt': now
            .subtract(const Duration(days: 7))
            .toUtc()
            .toIso8601String(),
        'status': 'PAID_OUT',
        'payoutUserId': 6,
        'paidOutAt': now
            .subtract(const Duration(days: 7, hours: 1))
            .toUtc()
            .toIso8601String(),
        'payoutAmount': 800.0,
      },
      for (final (n, st, uid, days) in [
        (2, 'COLLECTING', 3, 7),
        (3, 'PENDING', 1, 14),
        (4, 'PENDING', 5, 21),
      ])
        {
          'id': 'sc-$n',
          'cycleNumber': n,
          'scheduledRunAt': now
              .add(Duration(days: days))
              .toUtc()
              .toIso8601String(),
          'status': st,
          'payoutUserId': uid,
        },
    ];
    byId[s.id] = s;

    // A group a friend started, with the member's invitation still open.
    final o = DemoSusu(
      id: 'susu-2',
      name: 'Osu Savers',
      contribution: 100,
      frequency: 'MONTHLY',
      createdAt: now.subtract(const Duration(days: 2)),
      mine: false,
      inviterName: 'Lamar',
    );
    o.members.addAll([
      _Member(3, 'Lamar', role: 'ADMIN'),
      _Member(6, 'adwoa_boateng'),
    ]);
    o.invites.add(
      _Invite(
        id: 'inv-demo-link',
        channel: 'LINK',
        createdAt: now.subtract(const Duration(days: 2)),
        token: 'demo-invite-1',
      ),
    );
    byId[o.id] = o;
  }

  static DemoSusus get current {
    final b = DemoState.instance.bucket('susu');
    return (b['all'] ??= DemoSusus()) as DemoSusus;
  }

  final Map<String, DemoSusu> byId = {};
  int _seq = 2;
  int _inviteSeq = 0;

  String nextId() => 'susu-demo-${++_seq}';
  String nextInviteId() => 'inv-demo-${++_inviteSeq}';

  /// The groups the member belongs to (an invitation is not yet a group).
  List<DemoSusu> get mineNow {
    for (final s in byId.values) {
      s.settle();
    }
    return byId.values
        .where((s) => s.members.any((m) => m.id == _meId))
        .toList();
  }

  DemoSusu? byToken(String token) {
    for (final s in byId.values) {
      if (s.invites.any((i) => i.token == token)) return s;
    }
    return null;
  }
}

const String _contractBody =
    'AZAMAN SUSU LIABILITY CONTRACT\n\n'
    '1. You agree to pay your contribution in every cycle, on the day the '
    'schedule shows.\n\n'
    '2. When it is your turn you receive the full pot for that cycle. Your '
    'place in the order is fixed before the first cycle.\n\n'
    '3. If you miss a contribution you are given a short grace period. After '
    'that, what you owe is taken from the amount held for you, and the group '
    'is told.\n\n'
    '4. A group that is still being set up can be cancelled by its '
    'organiser. Once it is active it cannot.\n\n'
    '5. This is a demonstration contract. Nothing here is binding and no real '
    'money moves.';

DemoReply _notFound() => DemoReply.error(
  404,
  'We could not find that Susu group.',
  code: 'SUSU_NOT_FOUND',
);

DemoReply _env(Map<String, dynamic> data) =>
    DemoReply.ok({'success': true, 'data': data});

DemoReply? susuHandler(DemoCall call) {
  final path = call.path;
  if (path == '/liability-contract/active') {
    return _env({'contract': _contract()});
  }
  if (path != '/susu' && !path.startsWith('/susu/')) return null;
  // The vouch and legacy group routes keep their seeded answers.
  if (path.startsWith('/susu/vouches') || path.startsWith('/susu/groups')) {
    return null;
  }
  final all = DemoSusus.current;

  if (call.method == 'GET' && path == '/susu/me') {
    final status = call.query['status'];
    return _env({
      'susus': [
        for (final s in all.mineNow)
          if (status == null || status.isEmpty || s.status == status)
            s.summary(),
      ],
    });
  }

  final preview = RegExp(r'^/susu/invites/preview/([^/]+)$').firstMatch(path);
  if (call.method == 'GET' && preview != null) {
    final s = all.byToken(Uri.decodeComponent(preview.group(1)!));
    if (s == null) {
      return DemoReply.error(
        404,
        'This invitation is not valid any more.',
        code: 'INVITE_NOT_FOUND',
      );
    }
    final inv = s.invites.firstWhere(
      (i) => i.token == Uri.decodeComponent(preview.group(1)!),
    );
    return _env({
      'susu': {
        'name': s.name,
        'contributionUsdc': s.contribution,
        'frequency': s.frequency,
        'memberCount': s.members.length,
      },
      'inviter': {'displayName': s.inviterName},
      'expiresAt': inv.createdAt
          .add(const Duration(days: 7))
          .toUtc()
          .toIso8601String(),
    });
  }

  final redeem = RegExp(r'^/susu/invites/([^/]+)/redeem$').firstMatch(path);
  if (call.method == 'POST' && redeem != null) {
    final s = all.byToken(Uri.decodeComponent(redeem.group(1)!));
    if (s == null) {
      return DemoReply.error(
        404,
        'This invitation is not valid any more.',
        code: 'INVITE_NOT_FOUND',
      );
    }
    if (s.members.any((m) => m.id == _meId)) {
      return DemoReply.error(
        409,
        'You are already in this group.',
        code: 'ALREADY_MEMBER',
      );
    }
    if (s.status != 'CONFIGURING') {
      return DemoReply.error(
        409,
        'This group has already started.',
        code: 'SUSU_NOT_CONFIGURING',
      );
    }
    s.members.add(_Member(_meId, _me, status: 'PENDING_CONTRACT'));
    return DemoReply.created({
      'success': true,
      'data': {
        'member': {'susuGroupId': s.id, 'status': 'PENDING_CONTRACT'},
      },
    });
  }

  final inviteAction = RegExp(
    r'^/susu/invites/([^/]+)/(accept|decline|revoke)$',
  ).firstMatch(path);
  if (call.method == 'POST' && inviteAction != null) {
    final id = Uri.decodeComponent(inviteAction.group(1)!);
    for (final s in all.byId.values) {
      for (final inv in s.invites) {
        if (inv.id != id) continue;
        if (inv.status != 'PENDING') {
          return DemoReply.error(
            409,
            'This invitation has already been answered.',
            code: 'INVITE_NOT_PENDING',
          );
        }
        switch (inviteAction.group(2)) {
          case 'revoke':
            if (!s.mine) {
              return DemoReply.error(
                403,
                'Only the organiser can take back an invitation.',
                code: 'NOT_INITIATOR',
              );
            }
            inv.status = 'REVOKED';
            return _env({'invite': inv.toJson()});
          case 'decline':
            inv.status = 'DECLINED';
            return _env({'invite': inv.toJson()});
          default:
            inv.status = 'ACCEPTED';
            if (!s.members.any((m) => m.id == _meId)) {
              s.members.add(_Member(_meId, _me, status: 'PENDING_CONTRACT'));
            }
            return _env({
              'member': {'susuGroupId': s.id},
            });
        }
      }
    }
    return DemoReply.error(
      404,
      'This invitation is not valid any more.',
      code: 'INVITE_NOT_FOUND',
    );
  }

  if (call.method == 'POST' && path == '/susu') {
    final name = '${call.body['name'] ?? ''}'.trim();
    final amount = double.tryParse('${call.body['contributionUsdc']}');
    final frequency = '${call.body['frequency']}'.toUpperCase();
    if (name.isEmpty) {
      return DemoReply.error(
        400,
        'Give the group a name.',
        code: 'NAME_REQUIRED',
      );
    }
    if (amount == null || amount <= 0) {
      return DemoReply.error(
        400,
        'Enter a contribution greater than zero.',
        code: 'INVALID_AMOUNT',
      );
    }
    if (!const {'DAILY', 'WEEKLY', 'BIWEEKLY', 'MONTHLY'}.contains(frequency)) {
      return DemoReply.error(
        400,
        'Choose how often everyone pays.',
        code: 'INVALID_FREQUENCY',
      );
    }
    final s = DemoSusu(
      id: all.nextId(),
      name: name,
      contribution: amount,
      frequency: frequency,
      createdAt: DateTime.now(),
    );
    s.members.add(
      _Member(_meId, _me, status: 'PENDING_CONTRACT', role: 'ADMIN'),
    );
    final invites = call.body['invites'];
    if (invites is List) {
      for (final raw in invites) {
        if (raw is! Map) continue;
        final inv = _inviteFrom(all, s, raw);
        if (inv != null) s.invites.add(inv);
      }
    }
    all.byId[s.id] = s;
    return DemoReply.created({
      'success': true,
      'data': {
        'susu': s.detail(),
        'invites': [for (final i in s.invites) i.toJson()],
      },
    });
  }

  final scoped = RegExp(
    r'^/susu/([^/]+)/([a-z-]+(?:/[a-z]+)?)$',
  ).firstMatch(path);
  final single = RegExp(r'^/susu/([^/]+)$').firstMatch(path);
  final id = Uri.decodeComponent((scoped ?? single)?.group(1) ?? '');
  if (id.isEmpty || id == 'invites') return null;
  final s = all.byId[id];
  if (s == null) return _notFound();
  s.settle();

  if (call.method == 'GET' && single != null) {
    return _env({'susu': s.detail()});
  }
  final tail = scoped?.group(2);
  if (call.method == 'GET' && tail == 'members') {
    return _env({
      'members': [for (final m in s.members) m.toJson()],
    });
  }
  if (call.method == 'GET' && tail == 'cycles') {
    return _env({'cycles': s.cycles});
  }
  if (call.method == 'GET' && tail == 'contract') {
    return _env({'contract': _contract()});
  }

  if (call.method == 'POST' && tail == 'contract/accept') {
    if ('${call.body['contractHash']}' != _contractHash ||
        '${call.body['contractVersion']}' != _contractVersion) {
      return DemoReply.error(
        409,
        'The contract was updated. Read it again before you agree.',
        code: 'CONTRACT_VERSION_MISMATCH',
      );
    }
    final me = s.members.where((m) => m.id == _meId);
    if (me.isEmpty) {
      return DemoReply.error(
        403,
        'You are not in this group.',
        code: 'NOT_MEMBER',
      );
    }
    if (me.first.status == 'PENDING_CONTRACT') me.first.status = 'ACTIVE';
    s.settle();
    return _env({
      'acceptance': {'agreed': true},
      'susu': s.detail(),
    });
  }

  if (call.method == 'POST' && tail == 'invites') {
    if (!s.mine || s.status != 'CONFIGURING') {
      return DemoReply.error(
        409,
        'Invitations can only be added while you are setting the group up.',
        code: 'SUSU_NOT_CONFIGURING',
      );
    }
    final inv = _inviteFrom(all, s, call.body);
    if (inv == null) {
      return DemoReply.error(
        400,
        'Choose a friend or enter a phone number.',
        code: 'INVALID_INVITE',
      );
    }
    s.invites.add(inv);
    return DemoReply.created({
      'success': true,
      'data': {'invite': inv.toJson()},
    });
  }

  if (call.method == 'POST' && tail == 'cancel') {
    if (s.status == 'CANCELLED') return _env({'susu': s.detail()});
    if (!s.mine) {
      return DemoReply.error(
        403,
        'Only the organiser can cancel this group.',
        code: 'NOT_INITIATOR',
      );
    }
    if (s.status != 'CONFIGURING') {
      return DemoReply.error(
        409,
        'This group has already started, so it cannot be cancelled.',
        code: 'SUSU_NOT_CONFIGURING',
      );
    }
    s.status = 'CANCELLED';
    return _env({'susu': s.detail()});
  }

  if (call.method == 'POST' && tail == 'auto-retain') {
    final mine = s.members.where((m) => m.id == _meId);
    if (mine.isEmpty) {
      return DemoReply.error(
        403,
        'You are not in this group.',
        code: 'NOT_MEMBER',
      );
    }
    mine.first.autoRetain = call.body['enabled'] == true;
    return _env({'autoRetain': mine.first.autoRetain});
  }

  return null;
}

_Invite? _inviteFrom(DemoSusus all, DemoSusu s, Map raw) {
  final channel = '${raw['channel']}'.toUpperCase();
  final now = DateTime.now();
  final id = all.nextInviteId();
  switch (channel) {
    case 'FRIEND':
      final uid = raw['inviteeUserId'];
      final n = uid is num ? uid.toInt() : int.tryParse('$uid');
      if (n == null) return null;
      return _Invite(id: id, channel: 'FRIEND', createdAt: now, userId: n);
    case 'PHONE':
      final phone = '${raw['inviteePhone'] ?? ''}'.trim();
      if (phone.isEmpty) return null;
      return _Invite(id: id, channel: 'PHONE', createdAt: now, phone: phone);
    case 'LINK':
      return _Invite(
        id: id,
        channel: 'LINK',
        createdAt: now,
        token: 'demo-susu-link-$id',
      );
  }
  return null;
}

Map<String, dynamic> _contract() => {
  'version': _contractVersion,
  'contractHash': _contractHash,
  'body': _contractBody,
  'publishedAt': DateTime.utc(2026, 11, 1).toIso8601String(),
};
