// =============================================================================
// AZAMAN — Order Tracking Screen (Phase 3)
//
// Real-time order tracking with a live courier map, ETA countdown,
// status timeline, and driver info. Uses Google Maps Flutter for the map
// with custom markers for courier + delivery location.
//
// Reference: Uber Eats tracker, DoorDash live map
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/orders/order_progress.dart';
import 'package:azaman/screens/orders/order_tracking_widgets.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/screens/marketplace/leave_review_sheet.dart';
import 'package:azaman/models/business_models.dart';

// ── Providers ───────────────────────────────────────────────────────────────

/// Null means the server answered and the store has not started tracking this
/// order yet. That is a state, not a failure.
/// How often the open page refetches the order.
const Duration kOrderTrackingPoll = Duration(seconds: 15);

final orderTrackingProvider = FutureProvider.family<OrderTracking?, String>((
  ref,
  orderId,
) async {
  final res = await apiClient.get('/orders/$orderId/tracking');
  if (res.statusCode != 200) throw Exception('Failed to load tracking');
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  if (body['tracking'] == null) return null;
  return OrderTracking.fromJson(body['tracking'] as Map<String, dynamic>);
});

final orderTimelineProvider =
    FutureProvider.family<List<TimelineEvent>, String>((ref, orderId) async {
      final res = await apiClient.get('/orders/$orderId/tracking/timeline');
      if (res.statusCode != 200) return [];
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final list = body['timeline'] as List<dynamic>? ?? [];
      return list
          .map((e) => TimelineEvent.fromJson(e as Map<String, dynamic>))
          .toList();
    });

// ── Models ──────────────────────────────────────────────────────────────────

class OrderTracking {
  final String id;
  final String orderId;
  final double? courierLatitude;
  final double? courierLongitude;
  final double? courierHeading;
  final double? courierSpeedKmh;
  final double? deliveryLatitude;
  final double? deliveryLongitude;
  final String? deliveryAddress;
  final DateTime? estimatedArrival;
  final DateTime? actualArrival;
  final List<dynamic> timeline;
  final String? driverName;
  final String? driverPhone;
  final String? vehiclePlate;
  final DateTime? lastPingAt;
  final String? businessProfileId;

  OrderTracking({
    required this.id,
    required this.orderId,
    this.businessProfileId,
    this.courierLatitude,
    this.courierLongitude,
    this.courierHeading,
    this.courierSpeedKmh,
    this.deliveryLatitude,
    this.deliveryLongitude,
    this.deliveryAddress,
    this.estimatedArrival,
    this.actualArrival,
    this.timeline = const [],
    this.driverName,
    this.driverPhone,
    this.vehiclePlate,
    this.lastPingAt,
  });

  factory OrderTracking.fromJson(Map<String, dynamic> j) => OrderTracking(
    id: j['id'] as String,
    orderId: j['orderId'] as String,
    courierLatitude: j['courierLatitude'] != null
        ? (j['courierLatitude'] as num).toDouble()
        : null,
    courierLongitude: j['courierLongitude'] != null
        ? (j['courierLongitude'] as num).toDouble()
        : null,
    courierHeading: j['courierHeading'] != null
        ? (j['courierHeading'] as num).toDouble()
        : null,
    courierSpeedKmh: j['courierSpeedKmh'] != null
        ? (j['courierSpeedKmh'] as num).toDouble()
        : null,
    deliveryLatitude: j['deliveryLatitude'] != null
        ? (j['deliveryLatitude'] as num).toDouble()
        : null,
    deliveryLongitude: j['deliveryLongitude'] != null
        ? (j['deliveryLongitude'] as num).toDouble()
        : null,
    deliveryAddress: j['deliveryAddress'] as String?,
    estimatedArrival: j['estimatedArrival'] != null
        ? DateTime.tryParse(j['estimatedArrival'])
        : null,
    actualArrival: j['actualArrival'] != null
        ? DateTime.tryParse(j['actualArrival'])
        : null,
    timeline: j['timeline'] as List<dynamic>? ?? [],
    driverName: j['driverName'] as String?,
    driverPhone: j['driverPhone'] as String?,
    vehiclePlate: j['vehiclePlate'] as String?,
    businessProfileId: j['businessProfileId'] as String?,
    lastPingAt: j['lastPingAt'] != null
        ? DateTime.tryParse(j['lastPingAt'])
        : null,
  );
}

class TimelineEvent {
  final String status;
  final String note;
  final DateTime timestamp;

  TimelineEvent({
    required this.status,
    required this.note,
    required this.timestamp,
  });

  factory TimelineEvent.fromJson(Map<String, dynamic> j) => TimelineEvent(
    status: j['status'] as String,
    note: j['note'] as String? ?? '',
    timestamp: DateTime.parse(j['timestamp'] as String),
  );
}

// ── Screen ──────────────────────────────────────────────────────────────────

class OrderTrackingScreen extends ConsumerStatefulWidget {
  final String orderId;
  final String orderRef;

  const OrderTrackingScreen({
    super.key,
    required this.orderId,
    this.orderRef = '',
  });

  @override
  ConsumerState<OrderTrackingScreen> createState() =>
      _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends ConsumerState<OrderTrackingScreen> {
  GoogleMapController? _mapController;
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  LatLng? _courierPos;
  LatLng? _deliveryPos;
  CameraPosition? _initialCamera;

  late final void Function(Map<String, dynamic>) _orderLocationListener;
  late final void Function(Map<String, dynamic>) _orderStatusListener;
  late final void Function(Map<String, dynamic>) _orderEtaListener;

  /// Refetch while the order is open, so stage and courier changes show even
  /// when no socket event arrives (the demo has none). It stops once the order
  /// is delivered; the server's answer is still the only thing shown.
  Timer? _poll;

  @override
  void initState() {
    super.initState();

    _orderLocationListener = (data) {
      if (!mounted || !_isCurrentOrderEvent(data)) return;
      final lat = (data['latitude'] as num?)?.toDouble();
      final lng = (data['longitude'] as num?)?.toDouble();
      final heading = (data['heading'] as num?)?.toDouble();
      if (lat != null && lng != null) {
        final target = LatLng(lat, lng);
        if (_courierPos != null) {
          _animateMarkerTo(_courierPos!, target);
        } else {
          setState(() {
            _courierPos = target;
            _updateMarkersRealtime(lat, lng, heading ?? 0);
          });
        }
        _animateCameraToCourier();
      }
    };

    _orderStatusListener = (data) {
      if (!mounted || !_isCurrentOrderEvent(data)) return;
      ref.invalidate(orderTimelineProvider(widget.orderId));
      ref.invalidate(orderTrackingProvider(widget.orderId));

      final status = data['status'] as String? ?? '';
      if (status == 'delivered' || status == 'completed') {
        _reviewTriggered = false;
        Future.delayed(const Duration(seconds: 2), () {
          if (!mounted || _reviewTriggered) return;
          _reviewTriggered = true;
          _showReviewPrompt();
        });
      }
    };

    _orderEtaListener = (data) {
      if (!mounted || !_isCurrentOrderEvent(data)) return;
      ref.invalidate(orderTrackingProvider(widget.orderId));
    };

    _poll = Timer.periodic(kOrderTrackingPoll, (_) {
      if (!mounted) return;
      final events =
          ref.read(orderTimelineProvider(widget.orderId)).valueOrNull ??
          const <TimelineEvent>[];
      final done =
          currentStage([for (final e in events) e.status], arrived: false) ==
          TrackStage.delivered;
      if (done) {
        _poll?.cancel();
        return;
      }
      ref.invalidate(orderTimelineProvider(widget.orderId));
      ref.invalidate(orderTrackingProvider(widget.orderId));
    });

    // Join the order's socket room for real-time updates. The mounted guard
    // prevents a queued post-frame callback from registering listeners after
    // this screen has already been disposed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final socket = ref.read(socketServiceProvider);
      socket.joinOrderRoom(widget.orderId);
      socket.onOrderLocation(_orderLocationListener);
      socket.onOrderStatus(_orderStatusListener);
      socket.onOrderEta(_orderEtaListener);
    });
  }

  bool _isCurrentOrderEvent(Map<String, dynamic> data) {
    return data['orderId']?.toString() == widget.orderId;
  }

  @override
  void dispose() {
    _poll?.cancel();
    try {
      final socket = ref.read(socketServiceProvider);
      socket.leaveOrderRoom(widget.orderId);
      socket.removeOrderLocationListener(_orderLocationListener);
      socket.removeOrderStatusListener(_orderStatusListener);
      socket.removeOrderEtaListener(_orderEtaListener);
    } catch (_) {}
    super.dispose();
  }

  void _updateMarkersRealtime(double lat, double lng, double heading) {
    final markers = <Marker>{..._markers};
    markers.removeWhere((m) => m.markerId == const MarkerId('courier'));
    markers.add(
      Marker(
        markerId: const MarkerId('courier'),
        position: LatLng(lat, lng),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
        infoWindow: const InfoWindow(title: 'Courier'),
        rotation: heading,
      ),
    );
    _markers = markers;
  }

  void _animateCameraToCourier() {
    if (_mapController != null && _courierPos != null) {
      _mapController!.animateCamera(CameraUpdate.newLatLng(_courierPos!));
    }
  }

  /// Smoothly interpolate the courier marker between position updates
  /// instead of snapping — this is what makes tracking feel "alive."
  Future<void> _animateMarkerTo(
    LatLng from,
    LatLng to, {
    Duration duration = const Duration(milliseconds: 900),
  }) async {
    const steps = 30;
    final stepDuration = duration ~/ steps;
    for (var i = 1; i <= steps; i++) {
      await Future.delayed(stepDuration);
      if (!mounted) return;
      final t = i / steps;
      final lat = from.latitude + (to.latitude - from.latitude) * t;
      final lng = from.longitude + (to.longitude - from.longitude) * t;
      setState(() {
        _courierPos = LatLng(lat, lng);
        _markers = {
          ..._markers.where((m) => m.markerId.value != 'courier'),
          Marker(
            markerId: const MarkerId('courier'),
            position: LatLng(lat, lng),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueBlue,
            ),
            infoWindow: const InfoWindow(title: 'Courier'),
          ),
        };
      });
    }
  }

  bool _reviewTriggered = false;

  void _showReviewPrompt() {
    // Fetch the business profile for the review sheet
    final tracking = ref.read(orderTrackingProvider(widget.orderId));
    tracking.whenData((track) async {
      final bizId = track?.businessProfileId;
      if (bizId == null || bizId.isEmpty) return;

      // Try to get the business profile — if we can't, skip silently
      try {
        final res = await apiClient.get('/marketplace/business/$bizId');
        if (res.statusCode != 200 || !mounted) return;
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final bizData = body['business'] as Map<String, dynamic>? ?? body;
        final biz = BusinessProfile.fromJson(bizData);

        if (!mounted) return;
        LeaveReviewSheet.show(context, business: biz);
      } catch (_) {
        // Silently skip if business profile can't be loaded
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tracking = ref.watch(orderTrackingProvider(widget.orderId));
    final timeline = ref.watch(orderTimelineProvider(widget.orderId));
    final events = timeline.valueOrNull ?? const <TimelineEvent>[];
    final track = tracking.valueOrNull;
    if (track != null) _updateMapMarkers(track);
    final stage = currentStage([
      for (final e in events) e.status,
    ], arrived: track?.actualArrival != null);
    final updates = [
      for (final e in events)
        TrackUpdate(status: e.status, note: e.note, at: e.timestamp),
    ];

    return AzTwoToneFrame(
      title: 'Track order',
      showBack: true,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AzRoutes.shell);
        }
      },
      doodles: DoodlePage.marketplace,
      onRefresh: () async {
        ref.invalidate(orderTrackingProvider(widget.orderId));
        ref.invalidate(orderTimelineProvider(widget.orderId));
        await ref.read(orderTrackingProvider(widget.orderId).future);
      },
      upper: (context, tone) => TrackHero(
        key: const ValueKey('track-hero'),
        eta: track?.estimatedArrival,
        orderRef: widget.orderRef,
        stage: stage,
        loading: tracking.isLoading && track == null,
        tone: tone,
      ),
      lower: (context, tone) => tracking.when(
        loading: () => ActivitySkeleton(tone: tone),
        error: (err, _) => ActivityMessage(
          scene: AzStateScene.error,
          title: 'We could not load this order',
          body: 'Check your connection and try again.',
          tone: tone,
          actionLabel: 'Try again',
          onAction: () => ref.invalidate(orderTrackingProvider(widget.orderId)),
        ),
        data: (t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TrackRouteCard(
                tone: tone,
                stage: stage,
                map:
                    t != null &&
                        !kIsWeb &&
                        t.courierLatitude != null &&
                        t.courierLongitude != null
                    ? GoogleMap(
                        initialCameraPosition:
                            _initialCamera ??
                            CameraPosition(
                              target:
                                  _courierPos ?? const LatLng(5.6037, -0.1870),
                              zoom: 14,
                            ),
                        markers: _markers,
                        polylines: _polylines,
                        myLocationButtonEnabled: false,
                        zoomControlsEnabled: false,
                        onMapCreated: (controller) {
                          _mapController = controller;
                          _fitBounds();
                        },
                      )
                    : null,
              ),
              if (t == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
                  child: Text(
                    'Tracking starts when the store begins your order. Pull '
                    'down to check again.',
                    style: TextStyle(
                      color: tone.lowerSecondaryInk,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                ),
              if (t != null &&
                  (t.driverName != null || t.vehiclePlate != null)) ...[
                const SizedBox(height: 16),
                TrackCourierCard(
                  name: t.driverName,
                  plate: t.vehiclePlate,
                  phone: t.driverPhone,
                  tone: tone,
                ),
              ],
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 10),
                child: Text(
                  'Progress',
                  style: TextStyle(
                    color: tone.lower.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TrackStepsCard(updates: updates, tone: tone),
              if (t?.deliveryAddress != null) ...[
                const SizedBox(height: 16),
                TrackAddressCard(address: t!.deliveryAddress!, tone: tone),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _updateMapMarkers(OrderTracking track) {
    final courierLat = track.courierLatitude;
    final courierLng = track.courierLongitude;
    final delLat = track.deliveryLatitude;
    final delLng = track.deliveryLongitude;

    _courierPos = (courierLat != null && courierLng != null)
        ? LatLng(courierLat, courierLng)
        : null;
    _deliveryPos = (delLat != null && delLng != null)
        ? LatLng(delLat, delLng)
        : null;

    if (_courierPos != null) {
      _initialCamera ??= CameraPosition(target: _courierPos!, zoom: 14);
    }

    final markers = <Marker>{};
    if (_courierPos != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('courier'),
          position: _courierPos!,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
          infoWindow: const InfoWindow(title: 'Courier'),
          rotation: track.courierHeading ?? 0,
        ),
      );
    }
    if (_deliveryPos != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('delivery'),
          position: _deliveryPos!,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: const InfoWindow(title: 'Delivery Location'),
        ),
      );
    }
    _markers = markers;

    if (_courierPos != null && _deliveryPos != null) {
      _polylines = {
        Polyline(
          polylineId: const PolylineId('route'),
          points: [_courierPos!, _deliveryPos!],
          color: Colors.blue,
          width: 4,
          patterns: [PatternItem.dash(10), PatternItem.gap(10)],
        ),
      };
    }
  }

  void _fitBounds() {
    if (_mapController == null) return;
    if (_courierPos != null && _deliveryPos != null) {
      final bounds = LatLngBounds(
        southwest: LatLng(
          _courierPos!.latitude < _deliveryPos!.latitude
              ? _courierPos!.latitude
              : _deliveryPos!.latitude,
          _courierPos!.longitude < _deliveryPos!.longitude
              ? _courierPos!.longitude
              : _deliveryPos!.longitude,
        ),
        northeast: LatLng(
          _courierPos!.latitude > _deliveryPos!.latitude
              ? _courierPos!.latitude
              : _deliveryPos!.latitude,
          _courierPos!.longitude > _deliveryPos!.longitude
              ? _courierPos!.longitude
              : _deliveryPos!.longitude,
        ),
      );
      _mapController!.animateCamera(CameraUpdate.newLatLngBounds(bounds, 80));
    } else if (_courierPos != null) {
      _mapController!.animateCamera(
        CameraUpdate.newLatLngZoom(_courierPos!, 15),
      );
    }
  }
}
