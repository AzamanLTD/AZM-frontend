// Requires the disposable stay server and the preceding portal step.
// STAY_STEP is finish, rework, inspect or closed.
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _lab = bool.fromEnvironment('STAY_LAB');
const _step = String.fromEnvironment('STAY_STEP');
const _origin = 'http://127.0.0.1:53118';
const _housekeeper = 3;
const _colleague = 4;

void main() {
  // Before the test binding replaces the HTTP client.
  final network = _lab ? http.Client() : null;
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
  tearDownAll(() => network?.close());

  var worker = _housekeeper;
  final api = ApiClient(
    client: MockClient((request) async {
      final uri = Uri.parse('$_origin${request.url.path}');
      expect(
        uri.path,
        anyOf(
          '/api/business-os/hotel/housekeeping',
          startsWith('/api/business-os/hotel/housekeeping/'),
        ),
      );
      expect(request.headers['x-azaman-business'], 'stay-lab');
      final outgoing = http.Request(request.method, uri)
        ..followRedirects = false
        ..headers.addAll({
          'x-azaman-business': 'stay-lab',
          'x-lab-user': '$worker',
          'Content-Type': 'application/json',
        })
        ..bodyBytes = request.bodyBytes;
      return http.Response.fromStream(await network!.send(outgoing));
    }),
  );
  final staff = HotelStaffService(api, workplaceId: 'stay-lab');
  setUp(() => worker = _housekeeper);

  Matcher refused(String code) => throwsA(
    isA<ApiException>()
        .having((e) => e.statusCode, 'statusCode', 409)
        .having((e) => e.code, 'code', code),
  );

  /// The colleague neither sees nor can finish or take this task.
  Future<void> closedToColleague(String taskId) async {
    worker = _colleague;
    final theirs = await staff.myRooms();
    expect([...theirs.mine, ...theirs.open, ...theirs.doneToday], isEmpty);
    await expectLater(staff.finish(taskId), refused('NOT_YOUR_TASK'));
    await expectLater(staff.take(taskId), refused('TASK_TAKEN'));
    worker = _housekeeper;
  }

  test('finish the clean the portal assigned', () async {
    final task = (await staff.myRooms()).assigned.single;
    expect(task.room!.number, '204');
    expect(task.underWay, isTrue);
    expect(task.urgent, isTrue);
    expect(task.description, 'Guest left early');
    await closedToColleague(task.id);
    final done = await staff.finish(
      task.id,
      note: 'Beds and bathroom done',
      photoUrl: '$_origin/uploads/first.jpg',
    );
    expect(done.status, 'COMPLETED');
    expect(done.mine, isTrue);
    expect(done.afterPhotoUrl, '$_origin/uploads/first.jpg');
    final after = await staff.myRooms();
    expect(after.mine, isEmpty);
    expect(after.doneToday.single.id, task.id);
  }, skip: !_lab || _step != 'finish');

  test('read why it came back, and do it again', () async {
    final HousekeepingTask task = (await staff.myRooms()).sentBack.single;
    expect(task.inspectionReason, 'Hair in the shower drain');
    expect(task.room!.status, 'CLEANING');
    await closedToColleague(task.id);
    final done = await staff.finish(
      task.id,
      note: 'Drain cleared',
      photoUrl: '$_origin/uploads/second.jpg',
    );
    expect(done.status, 'COMPLETED');
    expect(done.needsRework, isFalse);
    expect(done.inspectionReason, isNull);
  }, skip: !_lab || _step != 'rework');

  test('inspect the second clean from mobile with a version check', () async {
    worker = 2;
    final task = (await staff.inspections()).single;
    expect(task.room!.number, '204');
    expect(task.afterPhotoUrl, '$_origin/uploads/second.jpg');
    worker = _housekeeper;
    await expectLater(
      staff.inspect(task, passed: true, note: ''),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 403)),
    );
    worker = 2;
    await expectLater(
      api.post(
        '/business-os/hotel/housekeeping/${task.id}/inspect',
        {'passed': true, 'expectedCompletedAt': '2000-01-01T00:00:00.000Z'},
        headers: {'x-azaman-business': 'stay-lab'},
      ),
      refused('NOT_READY_TO_INSPECT'),
    );
    await staff.inspect(task, passed: true, note: 'Good');
    expect(await staff.inspections(), isEmpty);
  }, skip: !_lab || _step != 'inspect');

  test('see it passed, with nothing left to do', () async {
    final rooms = await staff.myRooms();
    expect(rooms.mine, isEmpty);
    expect(rooms.open, isEmpty);
    final task = rooms.doneToday.single;
    expect(task.status, 'INSPECTED');
    expect(task.room!.status, 'AVAILABLE');
    expect(task.inspectionReason, isNull);
    await expectLater(staff.finish(task.id), refused('NOT_YOUR_TASK'));
  }, skip: !_lab || _step != 'closed');
}
