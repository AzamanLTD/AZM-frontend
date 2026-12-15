import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/susu_handlers.dart';
import 'package:azaman/models/susu_model.dart';
import 'package:azaman/services/api_client.dart';

Map<String, dynamic> _data(dynamic res) =>
    (jsonDecode(res.body) as Map<String, dynamic>)['data']
        as Map<String, dynamic>;

Future<Map<String, dynamic>> _create({
  List<Map<String, dynamic>> invites = const [],
}) async {
  final res = await DemoServer.post('/susu', {
    'name': 'Weekend Pot',
    'contributionUsdc': '25.00',
    'frequency': 'WEEKLY',
    'invites': invites,
  });
  expect(res!.statusCode, 201);
  return _data(res)['susu'] as Map<String, dynamic>;
}

/// Pushes every invite's answer time into the past, the way waiting would.
void _wait(String id) {
  final s = DemoSusus.current.byId[id]!;
  DemoSusus.current.byId[id] = s; // keep the same group
  for (final inv in s.invites) {
    inv.moveBack(const Duration(minutes: 5));
  }
}

void main() {
  setUp(() => DemoState.instance.reset());

  test('the seeded group and the invitation both read as models', () async {
    final list = _data(await DemoServer.get('/susu/me'))['susus'] as List;
    expect(list.map((e) => e['id']), ['susu-1']);
    SusuSummary.fromJson(Map<String, dynamic>.from(list.first as Map));
    final detail = _data(await DemoServer.get('/susu/susu-1'))['susu'] as Map;
    expect(
      SusuDetail.fromJson(Map<String, dynamic>.from(detail)).members,
      hasLength(4),
    );
    final contract = _data(await DemoServer.get('/susu/susu-1/contract'));
    LiabilityContract.fromJson(
      Map<String, dynamic>.from(contract['contract'] as Map),
    );
  });

  test(
    'a new group is pending until the contract is agreed and the people answer',
    () async {
      final susu = await _create(
        invites: [
          {'channel': 'FRIEND', 'inviteeUserId': 2},
          {'channel': 'FRIEND', 'inviteeUserId': 3},
        ],
      );
      final id = susu['id'] as String;
      expect(susu['status'], 'CONFIGURING');
      SusuDetail.fromJson(Map<String, dynamic>.from(susu));

      // Agreeing alone does not start it: two friends have not answered.
      await DemoServer.post('/susu/$id/contract/accept', {
        'contractVersion': 'v1.0',
        'contractHash': 'demo-contract-hash',
        'agreed': true,
      });
      var now = _data(await DemoServer.get('/susu/$id'))['susu'] as Map;
      expect(now['status'], 'CONFIGURING');

      _wait(id);
      now = _data(await DemoServer.get('/susu/$id'))['susu'] as Map;
      expect(now['status'], 'ACTIVE');
      expect((now['members'] as List), hasLength(3));
      expect((now['cycles'] as List), hasLength(3));
      final mine = _data(await DemoServer.get('/susu/me'))['susus'] as List;
      expect(mine.map((e) => e['id']), contains(id));
    },
  );

  test('a wrong contract hash is a conflict and nothing changes', () async {
    final id = (await _create())['id'] as String;
    await expectLater(
      DemoServer.post('/susu/$id/contract/accept', {
        'contractVersion': 'v0.9',
        'contractHash': 'old',
        'agreed': true,
      }),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
    );
    final members =
        _data(await DemoServer.get('/susu/$id/members'))['members'] as List;
    expect(members.single['status'], 'PENDING_CONTRACT');
  });

  test(
    'a phone number ending in 0 declines and keeps the group waiting',
    () async {
      final id =
          (await _create(
                invites: [
                  {'channel': 'PHONE', 'inviteePhone': '+233240000010'},
                ],
              ))['id']
              as String;
      await DemoServer.post('/susu/$id/contract/accept', {
        'contractVersion': 'v1.0',
        'contractHash': 'demo-contract-hash',
      });
      _wait(id);
      final s = _data(await DemoServer.get('/susu/$id'))['susu'] as Map;
      expect(s['status'], 'CONFIGURING');
    },
  );

  test(
    'cancel works while setting up, not once active, and repeats safely',
    () async {
      final id = (await _create())['id'] as String;
      final first = await DemoServer.post('/susu/$id/cancel', {});
      expect(_data(first)['susu']['status'], 'CANCELLED');
      final again = await DemoServer.post('/susu/$id/cancel', {});
      expect(again!.statusCode, 200);
      await expectLater(
        DemoServer.post('/susu/susu-1/cancel', {}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
      );
    },
  );

  test('a failed create makes no group', () async {
    DemoState.instance.failNext = true;
    await expectLater(
      DemoServer.post('/susu', {
        'name': 'x',
        'contributionUsdc': '5',
        'frequency': 'WEEKLY',
        'invites': [],
      }),
      throwsA(isA<ApiException>()),
    );
    final list = _data(await DemoServer.get('/susu/me'))['susus'] as List;
    expect(list, hasLength(1));
  });

  test(
    'the invite link previews, joins once, then asks for the contract',
    () async {
      final preview = _data(
        await DemoServer.get('/susu/invites/preview/demo-invite-1'),
      );
      SusuInvitePreview.fromJson(preview);
      final join = await DemoServer.post(
        '/susu/invites/demo-invite-1/redeem',
        {},
      );
      expect(join!.statusCode, 201);
      expect(_data(join)['member']['susuGroupId'], 'susu-2');
      await expectLater(
        DemoServer.post('/susu/invites/demo-invite-1/redeem', {}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
      );
      await DemoServer.post('/susu/susu-2/contract/accept', {
        'contractVersion': 'v1.0',
        'contractHash': 'demo-contract-hash',
      });
      final s = _data(await DemoServer.get('/susu/susu-2'))['susu'] as Map;
      expect(s['status'], 'ACTIVE');
    },
  );

  test('an unknown group or link is not found', () async {
    await expectLater(
      DemoServer.get('/susu/nope'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
    );
    await expectLater(
      DemoServer.get('/susu/invites/preview/nope'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
    );
  });
}
