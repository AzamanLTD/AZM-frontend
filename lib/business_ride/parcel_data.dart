// lib/business_ride/parcel_data.dart
// =============================================================================
// PARCELS ON A COACH.
//
// For whoever takes them in and hands them over:
//   GET | POST  /business-os/transit/cargo            the list, take one in
//   GET | PATCH /business-os/transit/cargo/:id        one, its price
//   PATCH       /business-os/transit/cargo/:id/status the next step
//   POST        /business-os/transit/cargo/:id/handover   with the code
//   POST        /business-os/transit/cargo/:id/code       a new code
//   POST        /business-os/transit/cargo/move           to another trip
//
// For the sender and the receiver:
//   GET /marketplace/transit/parcels, …/:id
//
// The price is written down, never said to be paid.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart' hide readTime;
import 'package:azaman/business_ride/parcel_request.dart';
import 'package:azaman/business_ride/trip_data.dart'
    show Trip, dayAndClock, readTime;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';

/// Where a parcel is, in the order it travels.
enum ParcelState {
  station('PENDING', 'At the station'),
  coach('LOADED', 'On the coach'),
  way('IN_TRANSIT', 'On the way'),
  lost('LOST', 'Not found'),
  handed('DELIVERED', 'Handed over'),
  returned('RETURNED', 'Returned'),
  unknown('', '—');

  const ParcelState(this.wire, this.words);
  final String wire;
  final String words;

  bool get over => this == handed || this == returned;

  static ParcelState of(Object? wire) => values.firstWhere(
    (s) => s.wire == wire && s != unknown,
    orElse: () => unknown,
  );
}

/// An operator's review of a delivery record, not proof of identity.
@immutable
class HandoverReview {
  const HandoverReview._(
    this.deliveryId,
    this.version,
    this.method,
    this.state,
    this.independent,
  );

  final String deliveryId, version, method, state;
  final bool independent;

  static HandoverReview? read(Json raw) {
    final delivery = readText(raw['deliveryId']);
    final version = readText(raw['version']);
    final method = readText(raw['method']);
    final state = readText(raw['state']);
    if (delivery == null ||
        version == null ||
        method == null ||
        state == null ||
        !const {'CODE', 'WITHOUT_CODE', 'PROOF_LINK'}.contains(method) ||
        !const {'PENDING', 'FOLLOW_UP', 'CHECKED'}.contains(state) ||
        raw['independent'] is! bool) {
      return null;
    }
    return HandoverReview._(
      delivery,
      version,
      method,
      state,
      raw['independent'] as bool,
    );
  }

  String get words => switch (method) {
    'CODE' => 'Collection code accepted',
    'WITHOUT_CODE' => 'Handover recorded without a code',
    _ => 'A proof link was recorded. Its contents are not verified.',
  };
}

@immutable
class Parcel {
  const Parcel({
    required this.id,
    required this.what,
    required this.sender,
    required this.receiver,
    required this.state,
    this.number,
    this.senderPhone,
    this.receiverPhone,
    this.kilos,
    this.price,
    this.fragile = false,
    this.next = const [],
    this.legacyPriceMissing = false,
    this.hasCode = false,
    this.blocked = false,
    this.needsTrip = false,
    this.tripId,
    this.businessId,
    this.updatedAt,
    this.transferArrivalId,
    this.arrivalStation,
    this.review,
    this.route = '—',
    this.leaves,
  });

  final String id;

  /// What is read aloud and typed: "W-7KQ2MX".
  final String? number;
  final String what;
  final String sender;
  final String? senderPhone;
  final String receiver;
  final String? receiverPhone;
  final String? kilos;
  final String? price;
  // A closed waybill may have one missing price recorded. Neither zero
  // nor a malformed or omitted amount means the server says it is absent.
  final bool legacyPriceMissing;
  bool get canPrice =>
      reviewed &&
      state != ParcelState.unknown &&
      (!state.over || (legacyPriceMissing && price == null));
  final bool fragile;
  final ParcelState state;

  /// What may come next, as the server allows it.
  final List<ParcelState> next;
  final bool hasCode;

  /// Too many wrong codes: only a new one helps.
  final bool blocked;

  /// Its trip was cancelled, or left without it.
  final bool needsTrip;
  final String? tripId;
  final String? businessId;

  // Send the server's UTC revision back unchanged. Neither a local date
  // nor an inferred trip can identify the leg the worker actually saw.
  final String? updatedAt;
  bool get reviewed =>
      isParcelId(id) &&
      isParcelId(tripId) &&
      isParcelId(businessId) &&
      updatedAt != null;

  bool get canHandOver =>
      reviewed &&
      !needsTrip &&
      (state == ParcelState.way || state == ParcelState.lost) &&
      next.contains(ParcelState.handed);

  static String? _revision(Object? value) {
    if (value is! String || value.length != 24 || !value.endsWith('Z')) {
      return null;
    }
    final date = DateTime.tryParse(value);
    return date?.toUtc().toIso8601String() == value ? value : null;
  }

  final String? transferArrivalId;
  final String? arrivalStation;
  final HandoverReview? review;

  /// An actual arrival event on this leg, never an estimated arrival time.
  bool get canTransfer =>
      state == ParcelState.way &&
      transferArrivalId != null &&
      tripId != null &&
      arrivalStation != null;
  final String route;
  final DateTime? leaves;

  String get trip => '$route, ${dayAndClock(leaves)}';

  factory Parcel.fromJson(Json j) {
    final trip = readMap(j['transitTrip']);
    final kilos = double.tryParse('${j['weightKg'] ?? ''}');
    return Parcel(
      id: readText(j['id']) ?? '',
      number: readText(j['waybillNumber']),
      what: readText(j['description']) ?? '—',
      sender: readText(j['senderName']) ?? '—',
      senderPhone: readText(j['senderPhone']),
      receiver: readText(j['receiverName']) ?? '—',
      receiverPhone: readText(j['receiverPhone']),
      kilos: kilos == null
          ? null
          : '${kilos == kilos.roundToDouble() ? kilos.toInt() : kilos} kg',
      price: readCedis(j['priceGhs']),
      legacyPriceMissing: j.containsKey('priceGhs') && j['priceGhs'] == null,
      fragile: j['fragile'] == true,
      state: ParcelState.of(j['status']),
      next: [for (final s in readTexts(j['nextSteps'])) ParcelState.of(s)],
      hasCode: j['hasCode'] == true,
      blocked: j['codeBlocked'] == true,
      needsTrip: j['needsTrip'] == true,
      tripId:
          j['transitTripId'] is String &&
              (!trip.containsKey('id') || trip['id'] == j['transitTripId'])
          ? j['transitTripId'] as String
          : null,
      businessId: j['businessProfileId'] is String
          ? j['businessProfileId'] as String
          : null,
      updatedAt: _revision(j['updatedAt']),
      transferArrivalId: readText(j['transferArrivalId']),
      review: j['status'] == 'DELIVERED'
          ? HandoverReview.read(readMap(j['handoverReview']))
          : null,
      arrivalStation: readText(trip['destination']),
      route: trip.isEmpty
          ? '—'
          : '${readText(trip['origin']) ?? '—'} to '
                '${readText(trip['destination']) ?? '—'}',
      leaves: readTime(trip['departureAt']),
    );
  }
}

/// One line of what happened to a parcel.
@immutable
class ParcelStep {
  const ParcelStep({
    required this.words,
    this.at,
    this.note,
    this.by,
    this.step,
    this.confirmation,
  });

  final String? step;

  final String words;
  final DateTime? at;
  final String? note;
  final String? by;
  final String? confirmation;

  bool get priceEvent => step == 'PRICE_CHANGED' || step == 'PRICE_RECORDED';

  static String _said(String? step) => switch (step) {
    'CREATED' => 'Taken in',
    'PRICE_RECORDED' => 'Price recorded',
    'PRICE_CHANGED' => 'Price changed',
    'LOADED' => 'Put on the coach',
    'UNLOADED' => 'Taken off the coach',
    'IN_TRANSIT' => 'Left',
    'ARRIVED' => 'Arrived',
    'DELIVERED' => 'Handed over',
    'RETURNED' => 'Returned',
    'LOST' => 'Not found',
    'MOVED' => 'Moved to another trip',
    'TRANSFER' => 'Received at a connecting station',
    'HANDOVER_CHECKED' => 'Handover record reviewed',
    'HANDOVER_FLAGGED' => 'Handover needs follow-up',
    'NEW_CODE' => 'New code made',
    _ => 'Changed',
  };

  /// As the business sees it.
  factory ParcelStep.fromJson(Json j) => ParcelStep(
    step: readText(j['step']),
    words: _said(readText(j['step'])),
    at: readTime(j['at']),
    note: readText(j['note']),
    by: readText(j['by']),
  );

  /// As the sender and the receiver see it, in the server's words.
  factory ParcelStep.shown(Json j, {bool delivered = false}) {
    final step = readText(j['step']);
    final at = readTime(j['at']);
    // A code confirms possession of the code, not the collector's identity.
    final method = delivered && step == 'DELIVERED' && at != null
        ? j['handoverMethod']
        : null;
    return ParcelStep(
      step: step,
      words: readText(j['text']) ?? _said(step),
      at: at,
      confirmation: switch (method) {
        'CODE' => 'Collection code accepted',
        'WITHOUT_CODE' => 'Operator recorded handover without a code',
        'PROOF_LINK' => 'Operator recorded a proof link',
        _ => null,
      },
    );
  }
}

/// A parcel and its code, which the desk sees this once.
typedef NewCode = ({Parcel parcel, String code});

class ParcelApi {
  ParcelApi(ApiClient client, String businessId)
    : _api = BusinessApi(client, businessId);

  final BusinessApi _api;

  static const _root = '/business-os/transit/cargo';

  Future<Json> limits([Json? update]) async {
    const path = '/business-os/transit/parcel-limits';
    final response = update == null
        ? await _api.read(path)
        : await _api.put(path, update);
    final saved = readMap(response['parcelLimits']);
    final kg = saved['maxWeightKg'];
    final size = saved['maxSize'];
    if (response['success'] != true ||
        !saved.containsKey('maxSize') ||
        !saved.containsKey('maxWeightKg') ||
        saved['allowFragile'] is! bool ||
        (size != null && !const ['SMALL', 'MEDIUM', 'LARGE'].contains(size)) ||
        (kg != null && !(kg is num && kg > 0 && kg <= 5000)) ||
        (update != null &&
            update.entries.any((e) => saved[e.key] != e.value))) {
      throw const FormatException('Parcel limits were not confirmed.');
    }
    return saved;
  }

  static Parcel _one(Json body) {
    final parcel = readMap(body['parcel']);
    if (parcel.isEmpty) throw const FormatException('No parcel came.');
    return Parcel.fromJson(parcel);
  }

  Future<List<Parcel>> _list(String query) async {
    final body = await _api.read('$_root$query');
    if (body['parcels'] is! List) {
      throw const FormatException('The parcels did not come.');
    }
    return readList(body['parcels'], Parcel.fromJson);
  }

  Future<List<Parcel>> all({String? tripId}) =>
      _list(tripId == null ? '' : '?tripId=${inPath(tripId)}');

  Future<ParcelRequestPage> requests({String? tripId, String? cursor}) async {
    final query = Uri(
      queryParameters: {
        if (tripId != null) 'tripId': tripId,
        if (cursor != null) 'cursor': cursor,
      },
    ).query;
    const path = '/business-os/transit/parcel-requests';
    final page = ParcelRequestPage.read(
      await _api.read(query.isEmpty ? path : '$path?$query'),
    );
    return ParcelRequestPage([
      for (final r in page.rows)
        if (r.status == 'REQUESTED' &&
            (tripId == null || r.transitTripId == tripId))
          r,
    ], page.nextCursor);
  }

  Future<void> decline(ParcelRequest request, String reason) async {
    if (!isParcelId(request.id) ||
        request.status != 'REQUESTED' ||
        !parcelDeclineReasons.containsKey(reason)) {
      throw const FormatException('Check the parcel request.');
    }
    final result = await _api.post(
      '/business-os/transit/parcel-requests/${inPath(request.id)}/decline',
      {'reason': reason},
    );
    final saved = readMap(result['request']);
    if (result['success'] != true ||
        saved['id'] != request.id ||
        saved['transitTripId'] != request.transitTripId ||
        saved['status'] != 'DECLINED' ||
        saved['declineReason'] != reason) {
      throw const FormatException('The decline was not confirmed.');
    }
  }

  /// The parcel with this number, typed with or without "W-".
  Future<Parcel?> find(String number) async =>
      (await _list('?waybill=${inPath(number.trim())}')).firstOrNull;

  Future<({Parcel parcel, List<ParcelStep> steps})> open(String id) async {
    final body = await _api.read('$_root/${inPath(id)}');
    final raw = readMap(body['parcel']);
    if (body['success'] != true ||
        raw['id'] != id ||
        raw['businessProfileId'] != _api.businessId) {
      throw const FormatException(
        'Check the waybill and open the parcel again.',
      );
    }
    return (
      parcel: _one(body),
      steps: readList(body['history'], ParcelStep.fromJson),
    );
  }

  // A walk-in may already have a waybill when its response is lost.
  // Never present an unchecked code or invite a second intake in that form.
  Future<NewCode> takeIn(Json fields) async {
    final result = await _api.post(_root, fields);
    final saved = readMap(result['parcel']);
    final parcel = Parcel.fromJson(saved);
    final code = result['handoverCode'];
    if (result['success'] != true ||
        code is! String ||
        !RegExp(r'^[0-9]{6}$').hasMatch(code) ||
        !parcel.reviewed ||
        parcel.number == null ||
        parcel.businessId != _api.businessId ||
        parcel.tripId != fields['transitTripId'] ||
        parcel.state != ParcelState.station ||
        saved['hasCode'] != true ||
        saved['codeBlocked'] != false ||
        saved['needsTrip'] != false ||
        parcel.price == null ||
        parcel.price != fields['priceGhs'] ||
        double.tryParse('${saved['weightKg']}') != fields['weightKg'] ||
        const [
          'description',
          'receiverName',
          'receiverPhone',
          'senderName',
          'senderPhone',
          'fragile',
        ].any((key) => saved[key] != fields[key])) {
      throw const FormatException(
        'Check the waybill before taking in this parcel again.',
      );
    }
    return (parcel: parcel, code: code);
  }

  Json _reviewOf(Parcel parcel, {bool recordingPrice = false}) {
    if (!parcel.reviewed ||
        parcel.businessId != _api.businessId ||
        parcel.state == ParcelState.unknown ||
        (parcel.state.over && !(recordingPrice && parcel.canPrice))) {
      throw const FormatException('Open the parcel again to check the trip.');
    }
    return {
      'expectedTripId': parcel.tripId,
      'expectedUpdatedAt': parcel.updatedAt,
    };
  }

  // A reply may arrive after a move, a handover, or an account switch.
  // Verify the entire record before displaying any confirmation or code.
  bool _matches(
    Json row,
    Parcel before,
    ParcelState state, {
    String? destinationTrip,
    bool assignsNumber = false,
  }) {
    final after = Parcel.fromJson(row);
    return after.reviewed &&
        row['id'] == before.id &&
        row['businessProfileId'] == before.businessId &&
        row['transitTripId'] == (destinationTrip ?? before.tripId) &&
        row['status'] == state.wire &&
        (assignsNumber && before.number == null
            ? after.number != null
            : row['waybillNumber'] == before.number) &&
        after.updatedAt!.compareTo(before.updatedAt!) > 0;
  }

  Future<NewCode> newCode(Parcel parcel) async {
    final version = _reviewOf(parcel);
    try {
      final result = await _api.post(
        '$_root/${inPath(parcel.id)}/code',
        version,
      );
      final code = result['handoverCode'];
      final saved = readMap(result['parcel']);
      if (result['success'] == true &&
          result['changed'] == true &&
          code is String &&
          RegExp(r'^[0-9]{6}$').hasMatch(code) &&
          saved['hasCode'] == true &&
          saved['codeBlocked'] == false &&
          _matches(saved, parcel, parcel.state, assignsNumber: true)) {
        return (parcel: Parcel.fromJson(saved), code: code);
      }
    } on ApiException catch (error) {
      if (error.statusCode >= 400 && error.statusCode < 500) rethrow;
    } catch (_) {
      // A lost or unreadable reply may have invalidated the previous code.
    }
    throw const FormatException(
      'Code change not confirmed. Check the parcel before making another code.',
    );
  }

  /// Never replay a write after a lost reply. Only a complete receipt for
  /// this parcel, business and leg confirms a change.
  Future<bool> _advance(
    Parcel parcel,
    ParcelState to, {
    String? code,
    String? reason,
  }) async {
    if (!parcel.reviewed ||
        parcel.businessId != _api.businessId ||
        to == ParcelState.unknown ||
        !parcel.next.contains(to) ||
        (to == ParcelState.handed && !parcel.canHandOver) ||
        (code != null &&
            (!parcel.hasCode ||
                parcel.blocked ||
                !RegExp(r'^[0-9]{6}$').hasMatch(code)))) {
      throw const FormatException('Open the parcel again to check the trip.');
    }
    final path = '$_root/${inPath(parcel.id)}';
    final review = _reviewOf(parcel);
    try {
      final result = code == null
          ? await _api.patch('$path/status', {
              ...review,
              'status': to.wire,
              'reason': ?reason,
            })
          : await _api.post('$path/handover', {...review, 'code': code});
      final saved = readMap(result['parcel']);
      if (result['success'] == true &&
          result['changed'] is bool &&
          _matches(saved, parcel, to)) {
        return result['changed'] as bool;
      }
    } catch (error) {
      if (error is ApiException &&
          error.statusCode >= 400 &&
          error.statusCode < 500) {
        rethrow;
      }
    }
    throw const FormatException(
      'Result unknown. Check the parcel before doing anything else.',
    );
  }

  Future<void> step(Parcel parcel, ParcelState to, {String? reason}) async {
    await _advance(parcel, to, reason: reason);
  }

  /// A null code is permitted only after an explicit staff confirmation.
  Future<bool> handOver(Parcel parcel, {required String? code}) =>
      _advance(parcel, ParcelState.handed, code: code);

  Future<void> price(Parcel parcel, String price) async {
    final review = _reviewOf(parcel, recordingPrice: true);
    final result = await _api.patch('$_root/${inPath(parcel.id)}', {
      ...review,
      'priceGhs': price,
    });
    final saved = readMap(result['parcel']);
    if (result['success'] != true ||
        !_matches(saved, parcel, parcel.state) ||
        readCedis(saved['priceGhs']) != price) {
      throw const FormatException(
        'Check the price on the waybill before trying again.',
      );
    }
  }

  Future<void> move(List<Parcel> parcels, Trip trip) async {
    final departure = trip.leaves?.toUtc().toIso8601String();
    final reviewed = {for (final parcel in parcels) parcel.id: parcel};
    if (!isParcelId(trip.id) ||
        !trip.waits ||
        trip.state == '—' ||
        departure == null ||
        departure.length != 24 ||
        trip.from == '—' ||
        trip.to == '—' ||
        parcels.isEmpty ||
        parcels.length > 200 ||
        parcels.length != reviewed.length ||
        parcels.any(
          (parcel) => parcel.canTransfer || parcel.state == ParcelState.lost,
        )) {
      throw const FormatException(
        'Check these parcels and choose another trip.',
      );
    }
    final versions = [
      for (final parcel in parcels) {'id': parcel.id, ..._reviewOf(parcel)},
    ];
    // A parcel already on that trip is not changed or returned by the API.
    reviewed.removeWhere((id, parcel) => parcel.tripId == trip.id);
    if (reviewed.isEmpty) {
      throw const FormatException('These parcels are already on this trip.');
    }
    try {
      final reply = await _api.post('$_root/move', {
        'parcelIds': [for (final parcel in parcels) parcel.id],
        'tripId': trip.id,
        'expectedParcels': versions,
        'expectedDepartureAt': departure,
        'origin': trip.from,
        'destination': trip.to,
      });
      final savedTrip = readMap(reply['trip']);
      final moved = reply['parcels'];
      if (reply['success'] == true &&
          reply['moved'] is int &&
          reply['moved'] == reviewed.length &&
          savedTrip['id'] == trip.id &&
          savedTrip['departureAt'] == departure &&
          savedTrip['origin'] == trip.from &&
          savedTrip['destination'] == trip.to &&
          moved is List &&
          moved.length == reviewed.length) {
        for (final item in moved) {
          final row = readMap(item);
          final before = reviewed.remove(row['id']);
          if (before == null ||
              !_matches(
                row,
                before,
                ParcelState.station,
                destinationTrip: trip.id,
              )) {
            throw const FormatException();
          }
        }
        if (reviewed.isEmpty) return;
      }
    } on ApiException catch (error) {
      if (error.statusCode >= 400 && error.statusCode < 500) rethrow;
    } catch (_) {
      // A partial receipt cannot confirm a batch. Read the whole list again.
    }
    throw const FormatException(
      'Move not confirmed. Check all the parcels before trying again.',
    );
  }

  Future<void> review(
    String id,
    HandoverReview record, {
    required bool followUp,
  }) async {
    final decision = followUp ? 'FOLLOW_UP' : 'CHECKED';
    final answer = await _api.post('$_root/${inPath(id)}/review', {
      'deliveryId': record.deliveryId,
      'version': record.version,
      'decision': decision,
    });
    final checked = HandoverReview.read(readMap(answer['review']));
    if (answer['success'] != true ||
        answer['changed'] is! bool ||
        checked == null ||
        checked.deliveryId != record.deliveryId ||
        !checked.independent ||
        checked.method != record.method ||
        checked.state != decision ||
        checked.version == record.version) {
      throw const FormatException(
        'Handover review not confirmed. Refresh the record.',
      );
    }
  }

  Future<void> transfer(Parcel parcel, Trip nextTrip) async {
    if (!parcel.canTransfer || nextTrip.leaves == null) {
      throw const FormatException(
        'Refresh the parcel and choose another departure.',
      );
    }
    final result = await _api.post('$_root/${inPath(parcel.id)}/transfer', {
      'fromTripId': parcel.tripId,
      'arrivalId': parcel.transferArrivalId,
      'tripId': nextTrip.id,
      'origin': nextTrip.from,
      'destination': nextTrip.to,
      'departureAt': nextTrip.leaves!.toUtc().toIso8601String(),
      'receivedAtStation': true,
    });
    final saved = _one(result);
    if (result['success'] != true ||
        result['changed'] is! bool ||
        saved.id != parcel.id ||
        saved.tripId != nextTrip.id ||
        saved.state != ParcelState.station ||
        saved.number != parcel.number) {
      throw const FormatException(
        'Transfer not confirmed. Refresh the parcel before trying again.',
      );
    }
  }
}

final parcelApiProvider = Provider.autoDispose.family<ParcelApi, String>(
  (ref, businessId) => ParcelApi(ref.watch(apiClientProvider), businessId),
);

/// Only requested items awaiting physical inspection.
final deskRequestsProvider = FutureProvider.autoDispose
    .family<ParcelRequestPage, (String, String?)>((ref, key) {
      ref.watch(authProvider.select((s) => s.user?.id));
      return ref.watch(parcelApiProvider(key.$1)).requests(tripId: key.$2);
    });

/// Every parcel of a business, or those of one trip.
final parcelsProvider = FutureProvider.autoDispose
    .family<List<Parcel>, (String, String?)>((ref, key) {
      ref.watch(authProvider.select((s) => s.user?.id));
      return ref.watch(parcelApiProvider(key.$1)).all(tripId: key.$2);
    });

final parcelProvider = FutureProvider.autoDispose
    .family<({Parcel parcel, List<ParcelStep> steps}), (String, String)>((
      ref,
      key,
    ) {
      ref.watch(authProvider.select((s) => s.user?.id));
      return ref.watch(parcelApiProvider(key.$1)).open(key.$2);
    });

// ── The sender and the receiver ─────────────────────────────────────────────

@immutable
class MyParcel {
  const MyParcel({
    required this.id,
    required this.what,
    required this.state,
    required this.iCollect,
    required this.sender,
    required this.receiver,
    required this.operatorName,
    required this.route,
    this.number,
    this.leaves,
    this.code,
    this.codeBlocked = false,
    this.steps = const [],
  });

  final String id;
  final String? number;
  final String what;
  final ParcelState state;

  /// They are the receiver; else they sent it.
  final bool iCollect;
  final String sender;
  final String receiver;
  final String operatorName;
  final String route;
  final DateTime? leaves;

  /// What the receiver says to get it. Gone once it was handed over.
  final String? code;
  final bool codeBlocked;
  final List<ParcelStep> steps;

  bool get arrived =>
      state == ParcelState.way &&
      (steps.lastOrNull?.step == 'ARRIVED' ||
          (steps.lastOrNull?.step == null &&
              steps.lastOrNull?.words == 'Arrived'));

  /// "Arrived" is a step, not a state of its own.
  String get words => arrived ? 'Arrived' : state.words;

  factory MyParcel.fromJson(Json j, {bool includeCode = true}) {
    final trip = readMap(j['trip']);
    final state = ParcelState.of(j['status']);
    final code = j['handoverCode'];
    final open = includeCode && !state.over && state != ParcelState.unknown;
    final blocked = open && j['codeBlocked'] == true;
    return MyParcel(
      id: readText(j['id']) ?? '',
      number: readText(j['waybillNumber']),
      what: readText(j['description']) ?? 'Parcel',
      state: state,
      iCollect: j['you'] == 'RECEIVER',
      sender: readText(j['senderName']) ?? '—',
      receiver: readText(j['receiverName']) ?? '—',
      operatorName: readText(readMap(j['operator'])['name']) ?? '—',
      route: trip.isEmpty
          ? '—'
          : '${readText(trip['origin']) ?? '—'} to '
                '${readText(trip['destination']) ?? '—'}',
      leaves: readTime(trip['departureAt']),
      code:
          open &&
              !blocked &&
              code is String &&
              RegExp(r'^[0-9]{6}$').hasMatch(code)
          ? code
          : null,
      codeBlocked: blocked,
      steps: readList(
        j['steps'],
        (row) => ParcelStep.shown(
          row,
          delivered: includeCode && state == ParcelState.handed,
        ),
      ).where((step) => !step.priceEvent).toList(growable: false),
    );
  }
}

bool isParcelId(String? id) =>
    id != null &&
    id != 'null' &&
    id != 'undefined' &&
    RegExp(r'^[A-Za-z0-9_-]{1,200}$').hasMatch(id);

/// Only a fresh owner-scoped read can supply the reason for a decline.
/// Notification text, including the action type, is not evidence of status.
final declinedParcelProvider = FutureProvider.autoDispose
    .family<ParcelRequest?, String>((ref, id) async {
      final account = ref.watch(authProvider.select(confirmedParcelMember));
      if (account == null || !isParcelId(id)) return null;
      final response = await ref
          .watch(apiClientProvider)
          .get('${ParcelRequestApi.path}/$id');
      if (response.statusCode != 200) throw const FormatException();
      final body = readMap(jsonDecode(response.body));
      final row = readMap(body['request']);
      if (body['success'] != true ||
          row['id'] != id ||
          row['status'] != 'DECLINED') {
        throw const FormatException();
      }
      return ParcelRequest.fromJson(row);
    });

/// A waybill can be older than the first page. Only the server supplies the code.
final myParcelProvider = FutureProvider.autoDispose.family<MyParcel?, String>((
  ref,
  id,
) async {
  final account = ref.watch(authProvider.select(confirmedParcelMember));
  if (account == null || !isParcelId(id)) return null;
  final res = await ref
      .watch(apiClientProvider)
      .get('/marketplace/transit/parcels/$id');
  if (res.statusCode != 200) return null;
  final body = readMap(jsonDecode(res.body));
  if (body['success'] != true) return null;
  final parcel = readMap(body['parcel']);
  if (parcel['id'] != id) return null;
  return MyParcel.fromJson(parcel);
});

/// History only contains summaries. Fetch a collection code separately each
/// time the customer opens a particular waybill.
class WaybillPage extends ParcelPage<MyParcel> {
  const WaybillPage(super.rows, super.nextCursor);

  factory WaybillPage.read(Json body, {String? after}) {
    final entries = body['parcels'];
    final cursor = body['nextCursor'];
    if (body['success'] != true ||
        entries is! List ||
        (cursor != null &&
            (cursor is! String ||
                cursor.trim().isEmpty ||
                cursor == after ||
                entries.isEmpty))) {
      throw const FormatException('Your parcels did not come.');
    }
    final seen = <String>{};
    final rows = <MyParcel>[];
    for (final entry in entries) {
      final row = readMap(entry);
      final id = row['id'];
      if (id is! String || !isParcelId(id) || !seen.add(id)) {
        throw const FormatException('Unexpected waybill in parcel history.');
      }
      rows.add(MyParcel.fromJson(row, includeCode: false));
    }
    return WaybillPage(rows, cursor as String?);
  }
}

Future<WaybillPage> readWaybills(ApiClient api, [String? after]) async {
  if (after != null && after.trim().isEmpty) throw const FormatException();
  final query = after == null
      ? ''
      : '?cursor=${Uri.encodeQueryComponent(after)}';
  final res = await api.get('/marketplace/transit/parcels$query');
  if (res.statusCode != 200) throw const FormatException();
  return WaybillPage.read(readMap(jsonDecode(res.body)), after: after);
}

final myParcelsProvider = FutureProvider.autoDispose<WaybillPage>((ref) {
  if (ref.watch(authProvider.select(confirmedParcelMember)) == null) {
    return const WaybillPage([], null);
  }
  return readWaybills(ref.watch(apiClientProvider));
});
