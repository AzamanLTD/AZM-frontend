import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';

final fuelRequestApiProvider = Provider<FuelRequestApi>((ref) {
  final userId = ref.watch(authProvider.select((auth) => auth.user?.id));
  final api = FuelRequestApi(
    ref.watch(apiClientProvider),
    userId: userId,
    // Keep the same attempt key across a transient loss of confirmation.
    // Replacing the API here could make a retry look like a new request.
    activeUser: () {
      final auth = ref.read(authProvider);
      return auth.sessionUnconfirmed ? null : auth.user?.id;
    },
  );
  ref.onDispose(api.close);
  return api;
});

class FuelRequestError implements Exception {
  const FuelRequestError(this.message, {this.uncertain = false, this.code});

  final String message;
  final String? code;
  final bool uncertain;

  @override
  String toString() => message;
}

typedef _Order = ({
  String businessProfileId,
  String locationId,
  String grade,
  String amountGhs,
});

bool _validId(String id) =>
    id != 'null' && id.length < 128 && RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id);

bool _valid(_Order order) =>
    _validId(order.businessProfileId) &&
    _validId(order.locationId) &&
    const {'PETROL', 'PREMIUM', 'DIESEL', 'LPG'}.contains(order.grade) &&
    RegExp(r'^(0|[1-9]\d{0,5})\.\d{2}$').hasMatch(order.amountGhs) &&
    order.amountGhs != '0.00';

/// The station can acknowledge the driver's request. This record never
/// establishes a price, pump assignment, sale or payment.
class FuelRequest {
  /// A staff view is never a driver's authority to cancel a request.
  factory FuelRequest.fromStation(Map<String, dynamic> row) =>
      FuelRequest._read(row, Object());

  const FuelRequest._({
    required this.id,
    required this.businessProfileId,
    required this.locationId,
    required this.station,
    required this.reference,
    required this.grade,
    required this.amountGhs,
    required this.status,
    required this.createdAt,
    required this.expiresAt,
    required this.acknowledgedAt,
    required Object session,
  }) : _session = session;

  final String id, businessProfileId, locationId, station, reference;
  final String grade, amountGhs, status;
  final DateTime createdAt, expiresAt;
  final DateTime? acknowledgedAt;
  final Object _session;

  bool get isPending => status == 'PENDING';
  bool get isActive => isPending || status == 'ACKNOWLEDGED';

  /// Only the status and acknowledgement time may change while a driver
  /// or attendant reviews the request.
  bool matches(FuelRequest other) =>
      id == other.id &&
      _order == other._order &&
      station == other.station &&
      reference == other.reference &&
      createdAt == other.createdAt &&
      expiresAt == other.expiresAt;

  _Order get _order => (
    businessProfileId: businessProfileId,
    locationId: locationId,
    grade: grade,
    amountGhs: amountGhs,
  );

  factory FuelRequest._read(Map<String, dynamic> row, Object session) {
    const invalid = FormatException('Unrecognised fuel request.');
    String field(String name) {
      final text = row[name];
      if (text is! String ||
          text.trim().isEmpty ||
          text != text.trim() ||
          text == 'null' ||
          text == '—') {
        throw invalid;
      }
      return text;
    }

    DateTime time(String name) {
      final raw = field(name);
      final parsed = DateTime.tryParse(raw);
      // The API returns UTC timestamps. DateTime.parse alone normalises
      // impossible days and times into a different calendar date.
      if (parsed == null ||
          !parsed.isUtc ||
          !RegExp(
            r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,6})?Z$',
          ).hasMatch(raw) ||
          !parsed.toIso8601String().startsWith(raw.substring(0, 19))) {
        throw invalid;
      }
      return parsed;
    }

    final request = FuelRequest._(
      id: field('id'),
      businessProfileId: field('businessProfileId'),
      locationId: field('locationId'),
      station: field('station'),
      reference: field('reference'),
      grade: field('grade'),
      amountGhs: field('amountGhs'),
      status: field('status'),
      createdAt: time('createdAt'),
      expiresAt: time('expiresAt'),
      acknowledgedAt: row['acknowledgedAt'] == null
          ? null
          : time('acknowledgedAt'),
      session: session,
    );
    final ack = request.acknowledgedAt;
    if (!_validId(request.id) ||
        !_valid(request._order) ||
        !RegExp(r'^[A-Z0-9]{6}$').hasMatch(request.reference) ||
        !const {
          'PENDING',
          'ACKNOWLEDGED',
          'CANCELLED',
          'EXPIRED',
        }.contains(request.status) ||
        !request.expiresAt.isAfter(request.createdAt) ||
        !row.containsKey('acknowledgedAt') ||
        (request.status == 'ACKNOWLEDGED') != (ack != null) ||
        (ack != null &&
            (ack.isBefore(request.createdAt) ||
                !ack.isBefore(request.expiresAt)))) {
      throw invalid;
    }
    return request;
  }
}

class FuelRequestApi {
  FuelRequestApi(
    this._client, {
    required this.userId,
    String? Function()? activeUser,
  }) : _activeUser = activeUser;

  static const _path = '/business/fuel-requests';
  final ApiClient _client;
  final String? userId;
  final String? Function()? _activeUser;
  final _session = Object();
  final _attempts = <_Order, String>{};
  bool _closed = false;

  void close() {
    _closed = true;
    _attempts.clear();
  }

  void _checkSession() {
    if (AppConfig.demoMode) {
      throw const FuelRequestError(
        'Fuel requests are unavailable in preview.',
        code: 'PREVIEW',
      );
    }
    if (_closed ||
        !_validId(userId ?? '') ||
        (_activeUser != null && _activeUser() != userId)) {
      throw const FuelRequestError(
        'Sign in to check your fuel request.',
        code: 'SESSION_CHANGED',
      );
    }
  }

  Future<FuelRequest?> current() async {
    final request = await _read(
      () => _client.get('$_path/current'),
      reading: true,
    );
    if (request != null) _attempts.remove(request._order);
    return request;
  }

  /// The public location list is keyed by business code, not by profile ID.
  /// It lists active outlets and can omit the internal businessProfileId.
  /// Never substitute a nearby or primary station for the selected branch.
  Future<List<FuelLine>> stationBoard({
    required String bizId,
    required String businessProfileId,
    required String locationId,
  }) async {
    _checkSession();
    const unreadable = FuelRequestError('Could not refresh this station.');
    const unavailable = FuelRequestError(
      'This station is unavailable. Go back and choose another station.',
      code: 'STATION_UNAVAILABLE',
    );
    if (!_validId(bizId) ||
        !_validId(businessProfileId) ||
        !_validId(locationId)) {
      throw unreadable;
    }
    final http.Response reply;
    try {
      reply = await _client.get(
        '/business/${Uri.encodeComponent(bizId)}/locations',
        requireAuth: false,
      );
    } catch (error) {
      _checkSession();
      if (error is ApiException && error.statusCode == 404) throw unavailable;
      throw unreadable;
    }
    _checkSession();
    if (reply.statusCode == 404) throw unavailable;
    if (reply.statusCode != 200) throw unreadable;
    final Object? body;
    try {
      body = jsonDecode(reply.body);
    } on FormatException {
      throw unreadable;
    }
    if (body is! Map || body['success'] != true || body['locations'] is! List) {
      throw unreadable;
    }
    final matches = (body['locations'] as List)
        .whereType<Map>()
        .where((row) => row['id'] == locationId)
        .toList();
    if (matches.isEmpty) throw unavailable;
    if (matches.length != 1) throw unreadable;
    final location = matches.single;
    if ((location.containsKey('bizId') && location['bizId'] != bizId) ||
        (location.containsKey('businessProfileId') &&
            location['businessProfileId'] != businessProfileId) ||
        (location.containsKey('isActive') && location['isActive'] != true)) {
      throw unavailable;
    }
    final raw = location['fuel'];
    if (raw is! List) throw unreadable;
    final grades = <String>{};
    final lines = <FuelLine>[];
    for (final entry in raw) {
      final line = FuelLine.tryParse(entry);
      if (entry is! Map ||
          line == null ||
          !grades.add(line.grade) ||
          !const {
            'AVAILABLE',
            'FINISHED',
            'NOT_CONFIRMED',
          }.contains(entry['state']) ||
          (entry.containsKey('isAvailable') &&
              entry['isAvailable'] != (entry['state'] == 'AVAILABLE'))) {
        throw unreadable;
      }
      lines.add(line);
    }
    return lines;
  }

  Future<FuelRequest> create({
    required String locationId,
    required String businessProfileId,
    required String grade,
    required String amountGhs,
  }) async {
    _checkSession();
    final order = (
      businessProfileId: businessProfileId,
      locationId: locationId,
      grade: grade,
      amountGhs: amountGhs,
    );
    if (!_valid(order)) {
      throw const FuelRequestError('Check the station, fuel and cedi amount.');
    }
    // Reuse the same request id on a lost or unverifiable answer, including
    // after leaving and reopening the page during this sign-in.
    final key = _attempts.putIfAbsent(order, () => const Uuid().v4());
    try {
      final answer = await _read(
        () => _client.post(_path, {
          'locationId': locationId,
          'businessProfileId': businessProfileId,
          'grade': grade,
          'amountGhs': amountGhs,
          'requestId': key,
        }),
      );
      if (answer == null || answer._order != order) throw _unconfirmed;
      if (_attempts[order] == key) _attempts.remove(order);
      return answer;
    } on FuelRequestError catch (error) {
      // A session challenge after dispatch says nothing about whether
      // the station received the request. Only retire a known refusal.
      if (!error.uncertain &&
          error.code != 'SESSION_CHANGED' &&
          _attempts[order] == key) {
        _attempts.remove(order);
      }
      rethrow;
    }
  }

  Future<FuelRequest> cancel(FuelRequest request) async {
    _checkSession();
    if (!identical(request._session, _session) || !request.isPending) {
      throw const FuelRequestError(
        'Check your current request before cancelling.',
      );
    }
    final answer = await _read(
      () => _client.post('$_path/${request.id}/cancel', {}),
    );
    if (answer == null ||
        answer.status != 'CANCELLED' ||
        !answer.matches(request)) {
      throw _unconfirmed;
    }
    return answer;
  }

  static const _unconfirmed = FuelRequestError(
    'Check your current fuel request. The change could not be confirmed.',
    uncertain: true,
  );

  Future<FuelRequest?> _read(
    Future<http.Response> Function() send, {
    bool reading = false,
  }) async {
    _checkSession();
    try {
      final response = await send();
      _checkSession();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(message: '', statusCode: response.statusCode);
      }
      final body = jsonDecode(response.body);
      if (body is Map<String, dynamic> &&
          body['success'] == true &&
          body.containsKey('request')) {
        final row = body['request'];
        if (reading && row == null) return null;
        if (row is Map<String, dynamic>) {
          return FuelRequest._read(row, _session);
        }
      }
    } on FuelRequestError {
      rethrow;
    } catch (error) {
      _checkSession();
      if (error is ApiException &&
          error is! SessionUnconfirmedException &&
          error.statusCode >= 400 &&
          error.statusCode < 500 &&
          error.statusCode != 408 &&
          (error.statusCode != 429 || error.code == 'REQUEST_LIMIT')) {
        throw FuelRequestError(switch (error.code) {
          'REQUEST_PENDING' =>
            'Check your current request before sending another.',
          'REQUEST_LIMIT' => 'Please wait before requesting fuel again.',
          'STATION_UNAVAILABLE' => 'This station is unavailable.',
          'GRADE_FINISHED' =>
            'The station just reported that this fuel is sold out.',
          'NO_ATTENDANT' =>
            'Nobody is set up to receive requests at this station.',
          'REQUEST_CHANGED' => 'This request changed. Check its latest status.',
          _ => 'Check your current request and the station details.',
        }, code: error.code);
      }
    }
    if (reading) {
      throw const FuelRequestError('Could not check your fuel request.');
    }
    throw _unconfirmed;
  }
}
