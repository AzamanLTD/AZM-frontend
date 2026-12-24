// lib/widgets/marketplace/nearby_map.dart
// =============================================================================
// THE MARKETPLACE MAP
//
// Picture pins on the real Google map (nearby_pins.dart decides and draws
// them). The first tap on a pin grows it and shows its facts; the second tap,
// or View in the bottom card, opens the business. A numbered circle zooms in,
// and lists its places when they share one spot.
//
// The map stays on screen while a search runs, finds nothing or fails; the
// bottom card says which of the three it is.
//
// A Presence place has a ring that spreads on the ground. Full: two rings.
// Lite: one, slower. Still: one that does not move.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:azaman/config.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/business_hours.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/nearby_business_row.dart';
import 'package:azaman/widgets/marketplace/nearby_map_markers.dart';
import 'package:azaman/widgets/marketplace/nearby_pins.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

typedef _Icon = ({BitmapDescriptor picture, Offset anchor});

/// Loads a picture for a pin at about [width] pixels, or null when it cannot.
typedef PinPhotoLoader = Future<ui.Image?> Function(String url, int width);

/// Stands in for the platform map in tests.
typedef MapCanvasBuilder =
    Widget Function(Set<Marker> markers, Set<Circle> circles);

class NearbyMap extends ConsumerStatefulWidget {
  const NearbyMap({
    super.key,
    required this.places,
    required this.here,
    required this.onOpen,
    required this.onMore,
    required this.onRetry,
    this.loading = false,
    this.failed = false,
    this.hasMore = false,
    this.avatarUrl,
    this.category,
    this.onCategory,
    this.bottomInset = 0,
    this.style,
    this.photoLoader = loadPinPhoto,
    this.canvasBuilder,
  });

  final List<BusinessLocation> places;
  final LatLng here;
  final ValueChanged<BusinessLocation> onOpen;

  /// Loads the next nearest places.
  final VoidCallback onMore;
  final VoidCallback onRetry;
  final bool loading;
  final bool failed;

  /// More places are in range than were loaded.
  final bool hasMore;
  final String? avatarUrl;

  /// The chosen category's wire, and what to do when another is picked. No
  /// category row when [onCategory] is null (the page is one category already).
  final String? category;
  final ValueChanged<String?>? onCategory;

  /// Height at the bottom covered by the app's own navigation.
  final double bottomInset;
  final String? style;
  final PinPhotoLoader photoLoader;
  final MapCanvasBuilder? canvasBuilder;

  @override
  ConsumerState<NearbyMap> createState() => _NearbyMapState();
}

class _NearbyMapState extends ConsumerState<NearbyMap>
    with SingleTickerProviderStateMixin {
  static const _startZoom = 14.0;

  /// The nearest places the map loads by itself.
  static const _fill = 60;

  GoogleMapController? _map;
  double _zoom = _startZoom;
  double _liveZoom = _startZoom;
  String? _selectedId;
  bool _framed = false;

  /// What the map shows. A new search empties the list while it runs; the pins
  /// stay until its answer arrives.
  late List<BusinessLocation> _places = widget.places;

  /// Finished pin pictures by what they show, and the photos inside them.
  final Map<String, _Icon> _icons = {};
  final Set<String> _drawing = {};
  final Map<String, ui.Image?> _photos = {};
  final Set<String> _photosLoading = {};

  late final Ticker _ticker = createTicker(_onTick);
  double _phase = 0;
  Duration _lastStep = Duration.zero;

  @override
  void didUpdateWidget(NearbyMap old) {
    super.didUpdateWidget(old);
    if (old.category != widget.category) _framed = false;
    if (widget.loading && widget.places.isEmpty) return;
    if (identical(_places, widget.places)) return;
    _places = widget.places;
    if (!_places.any((p) => p.id == _selectedId)) _selectedId = null;
    _frameResults();
    _fillMap();
  }

  @override
  void initState() {
    super.initState();
    _fillMap();
  }

  void _fillMap() {
    if (!widget.hasMore || _places.length >= _fill) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onMore();
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    for (final photo in _photos.values) {
      photo?.dispose();
    }
    super.dispose();
  }

  BusinessLocation? get _selected =>
      _places.where((p) => p.id == _selectedId).firstOrNull;

  // ── Camera ────────────────────────────────────────────────────────────────

  /// When nothing is in view at the opening zoom, pull back to the nearest
  /// few. Once per search, and never while the user is looking at a place.
  void _frameResults() {
    final map = _map;
    final near = _places
        .where((p) => p.hasCoordinates)
        .take(3)
        .toList(growable: false);
    if (_framed || map == null || near.isEmpty || _selectedId != null) return;
    _framed = true;
    final reach = metresPerPixel(widget.here.latitude, _liveZoom) * 150;
    if ((near.first.distanceKmOrNull ?? 0) * 1000 <= reach) return;
    _showAll([
      widget.here,
      for (final p in near) LatLng(p.latitude!, p.longitude!),
    ]);
  }

  void _showAll(List<LatLng> points) {
    final lats = points.map((p) => p.latitude);
    final lngs = points.map((p) => p.longitude);
    _map?.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(lats.reduce(math.min), lngs.reduce(math.min)),
          northeast: LatLng(lats.reduce(math.max), lngs.reduce(math.max)),
        ),
        72,
      ),
    );
  }

  void _tapPin(PlacePin pin) {
    AzamanHaptics.nav();
    if (pin.kind == PinKind.cluster) {
      final points = [
        for (final p in pin.places) LatLng(p.latitude!, p.longitude!),
      ];
      final first = worldPixel(points.first, 19);
      final oneSpot = points.every(
        (p) => (worldPixel(p, 19) - first).distance < 36,
      );
      oneSpot ? _list(pin.places) : _showAll(points);
      return;
    }
    if (pin.place.id == _selectedId) return widget.onOpen(pin.place);
    setState(() => _selectedId = pin.place.id);
    _map?.animateCamera(CameraUpdate.newLatLng(pin.position));
  }

  void _clear() {
    if (_selectedId != null) setState(() => _selectedId = null);
  }

  /// Several businesses at one address, or everything on the map.
  void _list(List<BusinessLocation> places) {
    final colors = ref.read(themeProvider).colors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.6,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            children: [
              for (final p in places)
                NearbyBusinessRow(
                  location: p,
                  onTap: () {
                    Navigator.pop(sheet);
                    widget.onOpen(p);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Pins ──────────────────────────────────────────────────────────────────

  static String? _photoOf(BusinessLocation p) => [
    p.coverPhotoUrl,
    p.businessLogoUrl,
  ].nonNulls.where((u) => u.startsWith('http')).firstOrNull;

  void _wantPhoto(String url) {
    if (_photos.containsKey(url) || !_photosLoading.add(url)) return;
    unawaited(
      widget.photoLoader(url, 320).then((image) {
        _photosLoading.remove(url);
        if (!mounted) {
          image?.dispose();
          return;
        }
        setState(() => _photos[url] = image);
      }),
    );
  }

  /// The finished picture for [key], or null while it is being drawn.
  _Icon? _icon(String key, PinArt Function() art) {
    final ready = _icons[key];
    if (ready != null || !_drawing.add(key)) return ready;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    unawaited(() async {
      try {
        final drawn = art();
        final bytes = await PinPainter.png(drawn, ratio);
        if (!mounted) return;
        setState(
          () => _icons[key] = (
            picture: BitmapDescriptor.bytes(
              bytes,
              width: drawn.size.width,
              height: drawn.size.height,
            ),
            anchor: Offset(
              drawn.ground.dx / drawn.size.width,
              drawn.ground.dy / drawn.size.height,
            ),
          ),
        );
      } catch (e) {
        // The plain coloured marker stays in place of a pin that cannot be
        // drawn.
        debugPrint('[NearbyMap] pin not drawn: $e');
      } finally {
        _drawing.remove(key);
      }
    }());
    return null;
  }

  _Icon? _cardIcon(BusinessLocation p, PinPainter painter, bool selected) {
    final url = _photoOf(p);
    if (url != null) _wantPhoto(url);
    final photo = _photos[url];
    String key({required bool withPhoto, required bool selected}) => [
      'card',
      painter.dark,
      withPhoto ? url : verticalOfWire(p.businessCategory),
      p.openStateNow(),
      p.hasPresence,
      if (selected) '${placeName(p)}|${placeFacts(p)}',
    ].join('|');
    final hasPhoto = photo != null;
    // While the wanted picture is drawn, the last one stays: never a blink
    // back to a plain marker.
    return _icon(
          key(withPhoto: hasPhoto, selected: selected),
          () => painter.card(p, photo: photo, selected: selected),
        ) ??
        _icons[key(withPhoto: false, selected: selected)] ??
        _icons[key(withPhoto: hasPhoto, selected: false)] ??
        _icons[key(withPhoto: false, selected: false)];
  }

  Marker _marker(PlacePin pin, PinPainter painter) {
    final selected = pin.place.id == _selectedId;
    final n = pin.places.length;
    final icon = switch (pin.kind) {
      PinKind.dot => _icon(
        'dot|${painter.dark}|${pin.hasPresence}',
        () => painter.dot(hasPresence: pin.hasPresence),
      ),
      PinKind.cluster => _icon(
        'group|${painter.dark}|$n|${pin.hasPresence}',
        () => painter.cluster(n, hasPresence: pin.hasPresence),
      ),
      PinKind.card => _cardIcon(pin.place, painter, selected),
    };
    return Marker(
      markerId: MarkerId(pin.id),
      position: pin.position,
      icon:
          icon?.picture ??
          BitmapDescriptor.defaultMarkerWithHue(
            buildNearbyMarkerSpecs([pin.place]).single.hue,
          ),
      anchor: icon?.anchor ?? const Offset(0.5, 1),
      alpha: _selectedId == null || selected ? 1 : 0.45,
      zIndexInt: selected
          ? 4
          : switch (pin.kind) {
              PinKind.dot => 1,
              PinKind.card => 2,
              PinKind.cluster => 3,
            },
      consumeTapEvents: true,
      onTap: () => _tapPin(pin),
    );
  }

  Marker? _me(PinPainter painter) {
    final url = widget.avatarUrl;
    if (url != null && url.startsWith('http')) _wantPhoto(url);
    final photo = _photos[url];
    final icon = _icon(
      'me|${painter.dark}|${photo == null ? '' : url}',
      () => painter.me(photo),
    );
    if (icon == null) return null;
    return Marker(
      markerId: const MarkerId('me'),
      position: widget.here,
      icon: icon.picture,
      anchor: icon.anchor,
      zIndexInt: 0,
      consumeTapEvents: true,
    );
  }

  // ── Presence rings ────────────────────────────────────────────────────────

  void _onTick(Duration elapsed) {
    // Twelve steps a second is smooth for a slow ring and light on the map.
    if (elapsed - _lastStep < const Duration(milliseconds: 83)) return;
    _lastStep = elapsed;
    setState(() => _phase = elapsed.inMilliseconds / 2600 % 1);
  }

  void _runRings(bool run) {
    if (run == _ticker.isActive) return;
    _lastStep = Duration.zero;
    run ? _ticker.start() : _ticker.stop();
  }

  Set<Circle> _rings(List<PlacePin> pins, AzTier tier) {
    final phases = switch (tier) {
      AzTier.full => [_phase, (_phase + 0.5) % 1],
      AzTier.lite => [_phase],
      AzTier.still => [0.6],
    };
    return {
      for (final pin in pins.where((p) => p.hasPresence).take(8))
        for (final (i, t) in phases.indexed)
          Circle(
            circleId: CircleId('${pin.id}|$i'),
            center: pin.position,
            radius: (6 + 32 * t) * metresPerPixel(pin.position.latitude, _zoom),
            fillColor: PinPainter.presence.withValues(alpha: 0.16 * (1 - t)),
            strokeColor: PinPainter.presence.withValues(alpha: 0.9 * (1 - t)),
            strokeWidth: 2,
          ),
    };
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final colors = theme.colors;
    final tier = azTierOf(context, ref);
    final painter = PinPainter(
      dark: colors.isDark,
      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
    );
    final pins = layoutPins(_places, zoom: _zoom, selectedId: _selectedId);
    final present = pins.any((p) => p.hasPresence);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _runRings(present && tier != AzTier.still);
    });

    final markers = {
      ?_me(painter),
      for (final pin in pins) _marker(pin, painter),
    };
    final circles = present ? _rings(pins, tier) : const <Circle>{};

    return Stack(
      children: [
        Positioned.fill(
          child:
              widget.canvasBuilder?.call(markers, circles) ??
              _googleMap(markers, circles),
        ),
        if (widget.onCategory != null)
          Positioned(top: 10, left: 0, right: 0, child: _chips(colors)),
        Positioned(
          left: 12,
          right: 12,
          bottom: widget.bottomInset,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _recenter(colors),
              const SizedBox(height: 10),
              _card(colors),
            ],
          ),
        ),
      ],
    );
  }

  Widget _googleMap(Set<Marker> markers, Set<Circle> circles) {
    if (!AppConfig.mapsConfigured) return const SizedBox.shrink();
    return GoogleMap(
      initialCameraPosition: CameraPosition(
        target: widget.here,
        zoom: _startZoom,
      ),
      // The map keeps a finger that starts on it: no page swipe over it.
      gestureRecognizers: const {
        Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      },
      markers: markers,
      circles: circles,
      padding: EdgeInsets.only(bottom: widget.bottomInset + 74),
      myLocationButtonEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      onMapCreated: (map) {
        _map = map;
        _frameResults();
      },
      onCameraMove: (camera) => _liveZoom = camera.zoom,
      onCameraIdle: () {
        if ((_liveZoom - _zoom).abs() > 0.05) {
          setState(() => _zoom = _liveZoom);
        }
      },
      onTap: (_) => _clear(),
      style: widget.style,
    );
  }

  static const _lift = [
    BoxShadow(color: Color(0x26000000), blurRadius: 10, offset: Offset(0, 3)),
  ];

  Widget _chips(AzamanColors colors) {
    const choices = <(String, String?)>[
      ('All', null),
      ('Eat', 'FOOD_BEVERAGE'),
      ('Shop', 'RETAIL'),
      ('Stay', 'HOSPITALITY'),
      ('Fuel', 'FUEL'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          for (final (label, wire) in choices) ...[
            Semantics(
              button: true,
              selected: widget.category == wire,
              child: ScaleTap(
                key: ValueKey('map-chip-$label'),
                onTap: () {
                  if (widget.category == wire) return;
                  AzamanHaptics.toggle();
                  _clear();
                  widget.onCategory!(wire);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: widget.category == wire
                            ? colors.textPrimary
                            : colors.surface,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: _lift,
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: widget.category == wire
                              ? colors.background
                              : colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 7),
          ],
        ],
      ),
    );
  }

  Widget _recenter(AzamanColors colors) => Semantics(
    button: true,
    label: 'Show where I am',
    child: ScaleTap(
      onTap: () {
        _clear();
        _map?.animateCamera(
          CameraUpdate.newLatLngZoom(widget.here, _startZoom),
        );
      },
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(17),
          boxShadow: _lift,
        ),
        child: Icon(
          HugeIconsStroke.location05,
          color: colors.textPrimary,
          size: 21,
        ),
      ),
    ),
  );

  String get _summary {
    final n = _places.where((p) => p.hasCoordinates).length;
    if (widget.loading) return 'Looking for places near you';
    if (widget.failed && n == 0) return 'Could not load places near you';
    if (n == 0) {
      final v = verticalOfWire(widget.category);
      return v == null ? 'No places near you yet' : 'No ${v.label} places here';
    }
    final count = widget.hasMore ? '$n+' : '$n';
    return n == 1 && !widget.hasMore
        ? '1 place near you'
        : '$count places near you';
  }

  Widget _card(AzamanColors colors) {
    final place = _selected;
    final TextStyle title = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );
    final empty = !_places.any((p) => p.hasCoordinates);
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: _lift,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: place == null
                  ? Text(_summary, style: title)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          placeName(place),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: title,
                        ),
                        if (placeFacts(place).isNotEmpty)
                          Text(
                            placeFacts(place),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.textSecondary,
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          if (place != null) ...[
            IconButton(
              tooltip: 'Directions',
              onPressed: () => launchUrl(
                Uri.parse(place.directionsUrl!),
                mode: LaunchMode.externalApplication,
              ),
              icon: Icon(
                HugeIconsStroke.navigation03,
                size: 20,
                color: colors.textPrimary,
              ),
            ),
            _action('View', () => widget.onOpen(place), colors),
          ] else if (widget.loading)
            Padding(
              padding: const EdgeInsets.all(14),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.textSecondary,
                ),
              ),
            )
          else if (widget.failed && empty)
            _action('Try again', widget.onRetry, colors)
          else if (!empty)
            _action('List', () => _list(_places), colors),
        ],
      ),
    );
  }

  Widget _action(String label, VoidCallback onTap, AzamanColors colors) =>
      TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          minimumSize: const Size(64, 48),
          foregroundColor: colors.background,
          backgroundColor: colors.textPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
          ),
        ),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      );
}

/// The shared picture cache, decoded at pin size. Null when the picture cannot
/// be loaded; the pin then shows the category's icon.
Future<ui.Image?> loadPinPhoto(String url, int width) async {
  final sized = sizedPictureUrl(url, width);
  final photo = await _pinPhoto(sized, width);
  // The sized copy could not be fetched: the original may still be there.
  return photo == null && sized != url ? _pinPhoto(url, width) : photo;
}

Future<ui.Image?> _pinPhoto(String url, int width) {
  final done = Completer<ui.Image?>();
  final stream = CachedNetworkImageProvider(
    url,
    maxWidth: width,
    headers: kPictureHeaders,
  ).resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  void finish(ui.Image? image) {
    stream.removeListener(listener);
    done.isCompleted ? image?.dispose() : done.complete(image);
  }

  listener = ImageStreamListener((info, _) {
    final image = info.image.clone();
    info.dispose();
    finish(image);
  }, onError: (_, __) => finish(null));
  stream.addListener(listener);
  return done.future;
}
