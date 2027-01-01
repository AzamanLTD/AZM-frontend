// =============================================================================
// A hotel's staff on their phones.
//
//   Housekeeper: GET  /business-os/hotel/housekeeping/mine
//                POST /business-os/hotel/housekeeping/:id/take
//                POST /business-os/hotel/housekeeping/:id/done { note, photoUrl }
//   Anyone with housekeeping or front desk rights:
//                POST /business-os/hotel/rooms/:id/problem { note, photoUrl }
//   Front desk:  GET  /business-os/hotel/front-desk?date=YYYY-MM-DD
//                POST /reservations/:id/checkin-by-id { azamanId }
//                PATCH /reservations/:id/checkin (a guest without an account)
//                PATCH /reservations/:id/checkout
//                GET  /business-os/hotel/rooms?status=AVAILABLE
//                POST /business-os/hotel/front-desk/:id/move-room
//                     { newRoomId, reason, expectedRoomId, expectedStatus }
//
// The same routes and rights as the business portal; the server decides.
// A photo is uploaded first (POST /chat/upload/image) and sent as its https
// address.
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_media_service.dart';

class HotelStaffService {
  final String? workplaceId;
  HotelStaffService(this._api, {this.workplaceId})
    : _headers = workplaceHeaders(workplaceId);
  final Map<String, String>? _headers;
  final ApiClient _api;

  static Object? _decode(String raw) => raw.isEmpty ? null : jsonDecode(raw);

  static Map _data(String raw) {
    final d = _decode(raw);
    final data = d is Map ? d['data'] : null;
    return data is Map ? data : const {};
  }

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static const _board = '/business-os/hotel/housekeeping';

  Future<List<HousekeepingTask>> inspections() async {
    if (workplaceId == null) throw StateError('Choose a hotel.');
    final res = await _api.get(_board, headers: _headers);
    final body = _decode(res.body);
    if (body case {'success': true, 'board': {'completed': final List rows}}) {
      return rows.map((row) {
        if (row is! Map ||
            row['businessProfileId'] != workplaceId ||
            row['status'] != 'COMPLETED') {
          throw const FormatException('Invalid inspection board.');
        }
        final task = HousekeepingTask.fromJson(row);
        if (task.id.isEmpty ||
            task.room == null ||
            task.room!.id != row['roomId'] ||
            task.completedAt == null) {
          throw const FormatException('Incomplete inspection task.');
        }
        return task;
      }).toList();
    }
    throw const FormatException('Missing inspection board.');
  }

  Future<void> inspect(
    HousekeepingTask task, {
    required bool passed,
    required String note,
  }) async {
    final reason = note.trim();
    if (workplaceId == null ||
        task.status != 'COMPLETED' ||
        task.completedAt == null ||
        task.id.isEmpty ||
        (!passed && reason.isEmpty) ||
        reason.length > 500) {
      throw const FormatException('Invalid inspection.');
    }
    final res = await _api
        .post('$_board/${Uri.encodeComponent(task.id)}/inspect', {
          'passed': passed,
          'expectedCompletedAt': task.completedAt!.toUtc().toIso8601String(),
          if (reason.isNotEmpty) 'notes': reason,
        }, headers: _headers);
    final body = _decode(res.body);
    if (body case {'success': true, 'task': final Map saved}) {
      if (saved['businessProfileId'] == workplaceId &&
          saved['id'] == task.id &&
          saved['roomId'] == task.room?.id &&
          saved['inspectionPassed'] == passed &&
          saved['status'] == (passed ? 'INSPECTED' : 'IN_PROGRESS')) {
        return;
      }
    }
    throw const FormatException('Inspection not confirmed.');
  }

  Future<MyRooms> myRooms() async {
    final res = await _api.get(
      '/business-os/hotel/housekeeping/mine',
      headers: _headers,
    );
    return MyRooms.fromJson(_data(res.body));
  }

  HousekeepingTask _taskAnswer(String raw, {bool requireStatus = false}) {
    final body = _decode(raw);
    if (body case {'success': true, 'data': final Map task}) {
      if (requireStatus && task['status'] is! String) {
        throw const FormatException('Missing task status.');
      }
      final hotel = task['businessProfileId'];
      if (hotel == null || workplaceId == null || hotel == workplaceId) {
        return HousekeepingTask.fromJson(task);
      }
    }
    throw const FormatException('Housekeeping change not confirmed.');
  }

  Future<HousekeepingTask> take(String taskId) async {
    final res = await _api.post(
      '/business-os/hotel/housekeeping/${Uri.encodeComponent(taskId)}/take',
      const <String, dynamic>{},
      headers: _headers,
    );
    return _taskAnswer(res.body);
  }

  Future<HousekeepingTask> finish(
    String taskId, {
    Map<String, dynamic>? checklistReview,
    String? note,
    String? photoUrl,
  }) async {
    final res = await _api.post(
      '/business-os/hotel/housekeeping/${Uri.encodeComponent(taskId)}/done',
      {
        'checklistReview': ?checklistReview,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        'photoUrl': ?photoUrl,
      },
      headers: _headers,
    );
    return _taskAnswer(res.body);
  }

  Future<HousekeepingTask> reportProblem(
    String roomId, {
    required String note,
    String? photoUrl,
  }) async {
    final words = note.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (roomId.trim().isEmpty || words.isEmpty || words.length > 300) {
      throw const FormatException('Check the room and description.');
    }
    final res = await _api.post(
      '/business-os/hotel/rooms/${Uri.encodeComponent(roomId)}/problem',
      {'note': note.trim(), 'photoUrl': ?photoUrl},
      headers: _headers,
    );
    final saved = _taskAnswer(utf8.decode(res.bodyBytes), requireStatus: true);
    final details = saved.description;
    if (saved.id.trim().isEmpty ||
        saved.taskType != 'MAINTENANCE' ||
        saved.status != 'PENDING' ||
        saved.room?.id != roomId ||
        saved.beforePhotoUrl != photoUrl ||
        (details != words &&
            details?.startsWith('$words \u00b7 reported by ') != true)) {
      throw const FormatException('Room report not confirmed.');
    }
    return saved;
  }

  /// Uploads a photo taken on the phone and returns its https address.
  Future<String> uploadPhoto(File file) async {
    final result = await ChatMediaService.instance.uploadImage(file);
    return result.url;
  }

  Future<FrontDeskDay> frontDesk(DateTime day) async {
    final res = await _api.get(
      '/business-os/hotel/front-desk?date=${_day(day)}',
      headers: _headers,
    );
    final d = _decode(res.body);
    final overview = d is Map ? d['overview'] : null;
    if (overview is! Map ||
        overview['arrivalList'] is! List ||
        overview['departureList'] is! List ||
        overview['inHouseList'] is! List) {
      throw const FormatException(
        'The front desk did not return the guest lists.',
      );
    }
    return FrontDeskDay.fromJson(overview);
  }

  /// Checks a guest in after looking at their photo ID: the AZM-ID typed
  /// must be the guest's. The legacy flag indicates a guest confirmation request.
  Future<bool> checkInById(String reservationId, String azamanId) async {
    final res = await _api.post(
      '/reservations/${Uri.encodeComponent(reservationId)}/checkin-by-id',
      {'azamanId': azamanId.trim()},
      headers: _headers,
    );
    final d = _decode(res.body);
    if (d is! Map || d['success'] != true) {
      throw const FormatException('Check-in was not confirmed.');
    }
    return d['paymentHeld'] == true;
  }

  /// A guest without an Azaman account has no code and no AZM-ID to show: the
  /// desk looks at their photo ID.
  Future<void> checkInWithoutAccount(String reservationId) async {
    await _api.patch(
      '/reservations/${Uri.encodeComponent(reservationId)}/checkin',
      body: const <String, dynamic>{},
      headers: _headers,
    );
  }

  Future<void> checkOut(String reservationId) async {
    await _api.patch(
      '/reservations/${Uri.encodeComponent(reservationId)}/checkout',
      headers: _headers,
    );
  }

  /// Rooms free to move a guest into. Needs the right to see rooms.
  Future<List<StaffRoom>> freeRooms() async {
    final res = await _api.get(
      '/business-os/hotel/rooms?status=AVAILABLE',
      headers: _headers,
    );
    final d = _decode(res.body);
    final rooms = d is Map ? d['rooms'] : null;
    if (res.statusCode != 200 ||
        d is! Map ||
        d['success'] != true ||
        rooms is! List) {
      throw const FormatException('Room availability was not confirmed.');
    }
    final seen = <String>{};
    final ready = <StaffRoom>[];
    for (final row in rooms) {
      final room = StaffRoom.fromJson(row);
      if (row is! Map ||
          room == null ||
          !seen.add(room.id) ||
          (row.containsKey('businessProfileId') &&
              row['businessProfileId'] != workplaceId)) {
        throw const FormatException('Could not verify this hotel’s rooms.');
      }
      if (room.status == 'AVAILABLE') ready.add(room);
    }
    return ready;
  }

  Future<void> moveRoom(
    String reservationId, {
    required String newRoomId,
    required String reason,
    required String expectedRoomId,
    required String expectedStatus,
  }) async {
    if (workplaceId == null ||
        workplaceId!.trim().isEmpty ||
        reservationId.trim().isEmpty ||
        expectedRoomId.trim().isEmpty ||
        expectedRoomId == newRoomId ||
        newRoomId.trim().isEmpty ||
        !const {
          'PENDING',
          'CONFIRMED',
          'CHECKED_IN',
        }.contains(expectedStatus) ||
        reason.trim().isEmpty) {
      throw const FormatException(
        'Check the reservation and room before moving.',
      );
    }
    final response = await _api.post(
      '/business-os/hotel/front-desk/${Uri.encodeComponent(reservationId)}/move-room',
      {
        'newRoomId': newRoomId,
        'reason': reason.trim(),
        'expectedRoomId': expectedRoomId,
        'expectedStatus': expectedStatus,
      },
      headers: _headers,
    );
    final body = _decode(response.body);
    final data = body is Map ? body['data'] : null;
    final moved = data is Map ? data['reservation'] : null;
    if (response.statusCode != 200 ||
        body is! Map ||
        body['success'] == false ||
        data is! Map ||
        data['ok'] != true ||
        moved is! Map ||
        moved['id'] != reservationId ||
        moved['businessProfileId'] != workplaceId ||
        moved['serviceItemId'] != newRoomId ||
        moved['status'] != expectedStatus) {
      throw const FormatException('Room move was not confirmed.');
    }
  }
}

final hotelStaffServiceProvider = Provider<HotelStaffService>(
  (ref) => HotelStaffService(
    ref.watch(apiClientProvider),
    workplaceId: ref.watch(workBusinessIdProvider),
  ),
);

final myRoomsProvider = FutureProvider.autoDispose<MyRooms>(
  (ref) => ref.watch(hotelStaffServiceProvider).myRooms(),
);

final frontDeskDayProvider = FutureProvider.autoDispose
    .family<FrontDeskDay, DateTime>(
      (ref, day) => ref.watch(hotelStaffServiceProvider).frontDesk(day),
      dependencies: [hotelStaffServiceProvider],
    );
