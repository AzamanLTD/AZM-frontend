import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/nearby_location_resolver.dart';
import 'package:azaman/models/business_models.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/visual/az_tier.dart';

const _gold = Color(0xffffcd60);
const _ink = Color(0xff103739);

/// Fuel remains a directory until the attended forecourt is operational.
class FuelEntranceScreen extends StatefulWidget {
  const FuelEntranceScreen({
    super.key,
    required this.isDark,
    this.tier = AzTier.lite,
    this.resolver = const PlatformNearbyLocationResolver(),
  });
  final bool isDark;
  final AzTier tier;
  final NearbyLocationResolver resolver;
  @override
  State<FuelEntranceScreen> createState() => _FuelEntranceScreenState();
}

class _FuelEntranceScreenState extends State<FuelEntranceScreen> {
  final search = TextEditingController();
  final focus = FocusNode();
  bool active = false;
  bool nearby = false;
  int revision = 0;
  void start(bool near) {
    if (near) {
      focus.unfocus();
      search.clear();
    }
    setState(() {
      active = true;
      nearby = near;
      revision++;
    });
  }

  @override
  void dispose() {
    focus.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDark;
    final tier = MediaQuery.disableAnimationsOf(context)
        ? AzTier.still
        : widget.tier;
    final compact = active || MediaQuery.sizeOf(context).height < 480;
    final surface = dark ? const Color(0xff101c20) : const Color(0xfff6f5ef);
    final ink = dark ? Colors.white : _ink;
    final panel = dark ? const Color(0xff223338) : Colors.white;
    final duration = Duration(
      milliseconds: switch (tier) {
        AzTier.full => 320,
        AzTier.lite => 180,
        AzTier.still => 0,
      },
    );
    return Scaffold(
      key: const ValueKey('fuel-entrance'),
      backgroundColor: surface,
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Stack(
                children: [
                  AnimatedContainer(
                    key: const ValueKey('entrance-hero-fuel'),
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    height:
                        MediaQuery.paddingOf(context).top +
                        (compact ? 108 : 238),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomLeft,
                        end: Alignment.topRight,
                        colors: [
                          Color(0xff09282e),
                          Color(0xff155051),
                          Color(0xff296663),
                        ],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ExcludeSemantics(
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(
                                  begin: tier == AzTier.full ? 0 : 1,
                                  end: 1,
                                ),
                                duration: tier == AzTier.full
                                    ? const Duration(milliseconds: 850)
                                    : Duration.zero,
                                builder: (_, t, child) =>
                                    CustomPaint(painter: _Road(t)),
                              ),
                            ),
                          ),
                          Positioned(
                            right: 0,
                            top: compact ? 0 : 16,
                            bottom: compact ? 23 : 19,
                            width:
                                MediaQuery.sizeOf(context).width *
                                (compact ? .38 : .61),
                            child: ExcludeSemantics(
                              child: Image.asset(
                                'assets/visual/vehicles/fuel_station.webp',
                                fit: compact ? BoxFit.contain : BoxFit.cover,
                                errorBuilder: (_, error, stack) => const Icon(
                                  HugeIconsStroke.fuelStation,
                                  size: 56,
                                  color: _gold,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 12,
                            top: 12,
                            child: Semantics(
                              button: true,
                              label: 'Back to the marketplace',
                              child: IconButton(
                                constraints: const BoxConstraints.tightFor(
                                  width: 48,
                                  height: 48,
                                ),
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.white12,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () => Navigator.maybePop(context),
                                icon: const Icon(HugeIconsStroke.arrowLeft01),
                              ),
                            ),
                          ),
                          Positioned(
                            left: compact ? 72 : 22,
                            top: compact ? 16 : 75,
                            width: MediaQuery.sizeOf(context).width * .34,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Fuel',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: compact ? 28 : 54,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1.7,
                                ),
                              ),
                            ),
                          ),
                          if (!compact)
                            Positioned(
                              left: 24,
                              top: 150,
                              width: MediaQuery.sizeOf(context).width * .35,
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Station finder',
                                  style: TextStyle(
                                    color: _gold,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  AnimatedPadding(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      MediaQuery.paddingOf(context).top + (compact ? 78 : 208),
                      16,
                      5,
                    ),
                    child: Material(
                      color: panel,
                      elevation: 3,
                      shadowColor: Colors.black26,
                      borderRadius: BorderRadius.circular(22),
                      child: TextField(
                        controller: search,
                        focusNode: focus,
                        style: TextStyle(color: ink),
                        textInputAction: TextInputAction.search,
                        onTap: () {
                          if (!active || nearby) start(false);
                        },
                        onChanged: (_) => setState(() {
                          active = true;
                          nearby = false;
                        }),
                        onSubmitted: (_) => start(false),
                        decoration: InputDecoration(
                          hintText: 'Find a station',
                          hintStyle: TextStyle(
                            color: ink.withValues(alpha: .75),
                          ),
                          prefixIcon: Icon(
                            HugeIconsStroke.search01,
                            color: ink,
                          ),
                          suffixIcon: search.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    search.clear();
                                    start(false);
                                  },
                                  icon: Icon(
                                    HugeIconsStroke.cancel01,
                                    color: ink,
                                  ),
                                ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              sliver: SliverList.list(
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _gold,
                          foregroundColor: _ink,
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () {
                          focus.unfocus();
                          search.clear();
                          start(false);
                        },
                        icon: const Icon(HugeIconsStroke.fuelStation),
                        label: const Text('All stations'),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ink,
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () => start(true),
                        icon: const Icon(HugeIconsStroke.location01),
                        label: const Text('Near me'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  if (active)
                    _Directory(
                      resolver: widget.resolver,
                      nearby: nearby,
                      term: search.text.trim(),
                      revision: revision,
                      ink: ink,
                      panel: panel,
                      onClear: () {
                        search.clear();
                        start(false);
                      },
                    )
                  else ...[
                    Text(
                      'Find your next stop',
                      style: TextStyle(
                        color: ink,
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Search by station or brand name. Choose Near me to use your location once and see mapped branches within 10 km.',
                      style: TextStyle(
                        color: ink.withValues(alpha: .81),
                        height: 1.5,
                        fontSize: 15,
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  Divider(color: ink.withValues(alpha: .14)),
                  const SizedBox(height: 8),
                  Text(
                    'Price per litre: \u2014',
                    style: TextStyle(color: ink, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Fuel purchases are not open yet.',
                    style: TextStyle(color: ink.withValues(alpha: .76)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Road extends CustomPainter {
  const _Road(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(-8, h * .93)
      ..cubicTo(w * .4, h * .63, w * .52, h * 1.05, w + 15, h * .60);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 30
      ..color = const Color(0xff102f35);
    canvas.drawPath(path, pen);
    pen
      ..strokeWidth = 2
      ..color = _gold;
    final m = path.computeMetrics().first;
    for (double d = 0; d < m.length * progress; d += 20) {
      canvas.drawPath(m.extractPath(d, d + 10), pen);
    }
  }

  @override
  bool shouldRepaint(_Road old) => progress != old.progress;
}

class _Directory extends ConsumerStatefulWidget {
  const _Directory({
    required this.resolver,
    required this.nearby,
    required this.term,
    required this.revision,
    required this.ink,
    required this.panel,
    required this.onClear,
  });
  final NearbyLocationResolver resolver;
  final bool nearby;
  final String term;
  final int revision;
  final Color ink, panel;
  final VoidCallback onClear;
  @override
  ConsumerState<_Directory> createState() => _DirectoryState();
}

class _DirectoryState extends ConsumerState<_Directory> {
  final stations = <String, BusinessProfile>{};
  final branches = <String, BusinessLocation>{};
  Timer? debounce;
  int generation = 0;
  String? cursor;
  int? next;
  ({double lat, double lng})? origin;
  bool loading = false;
  String? error;
  bool get more => widget.nearby ? next != null : cursor != null;
  @override
  void initState() {
    super.initState();
    _reset(false);
  }

  @override
  void didUpdateWidget(_Directory old) {
    super.didUpdateWidget(old);
    if (widget.revision != old.revision ||
        widget.term != old.term ||
        widget.nearby != old.nearby) {
      _reset(widget.revision == old.revision && widget.term.isNotEmpty);
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  void _reset(bool delay) {
    generation++;
    debounce?.cancel();
    stations.clear();
    branches.clear();
    cursor = null;
    next = null;
    origin = null;
    error = null;
    loading = true;
    if (delay) {
      debounce = Timer(const Duration(milliseconds: 300), _load);
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    final id = ++generation;
    final api = ref.read(businessServiceProvider);
    bool current() => mounted && generation == id;
    if (!loading) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      if (widget.nearby) {
        if (origin == null) {
          final pos = await widget.resolver.resolve().timeout(
            const Duration(seconds: 15),
          );
          if (!current()) return;
          origin = (lat: pos.latitude, lng: pos.longitude);
        }
        final page = next ?? 0;
        final result = await api.searchNearby(
          lat: origin!.lat,
          lng: origin!.lng,
          category: 'FUEL',
          verified: true,
          page: page,
          radiusKm: 10,
        );
        if (!current()) return;
        for (final b in result.locations) {
          final km = b.distanceKmOrNull;
          if (b.isActive &&
              b.id.isNotEmpty &&
              b.businessCategory == 'FUEL' &&
              b.businessVerified == true &&
              km != null &&
              km >= 0 &&
              km <= 10) {
            branches[b.id] = b;
          }
        }
        next = result.hasMore && (result.nextPage ?? 0) > page
            ? result.nextPage
            : null;
      } else {
        final result = await api.searchBusinesses(
          q: widget.term,
          category: 'FUEL',
          verified: true,
          cursor: cursor,
        );
        if (!current()) return;
        for (final b in result.businesses) {
          if (b.category == 'FUEL' &&
              b.isVerified &&
              !b.isSuspended &&
              b.bizId.isNotEmpty &&
              b.id.isNotEmpty) {
            stations[b.bizId] = b;
          }
        }
        cursor = result.hasMore && result.nextCursor != cursor
            ? result.nextCursor
            : null;
      }
    } catch (_) {
      if (current()) {
        error = widget.nearby && origin == null
            ? 'Location unavailable. Check location access or search by name.'
            : 'Could not load stations.';
      }
    } finally {
      if (current()) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final empty = branches.isEmpty && stations.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.nearby ? 'Mapped branches within 10 km' : 'Verified stations',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: widget.ink,
          ),
        ),
        const SizedBox(height: 12),
        for (final b in stations.values)
          Card(
            key: ValueKey(b.bizId),
            color: widget.panel,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            child: _Stop(station: b),
          ),
        for (final b in branches.values)
          Card(
            color: widget.panel,
            elevation: 0,
            child: _Branch(stop: b, near: true),
          ),
        if (loading)
          const LinearProgressIndicator()
        else if (error != null) ...[
          Text(error!, style: TextStyle(color: widget.ink)),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ] else if (more)
          TextButton(onPressed: _load, child: const Text('More stations'))
        else if (empty)
          Text(
            widget.nearby
                ? 'No verified branches mapped within 10 km.'
                : widget.term.isEmpty
                ? 'No verified stations listed yet.'
                : 'No verified station matched that name.',
            style: TextStyle(color: widget.ink, height: 1.45),
          ),
        if (widget.nearby || widget.term.isNotEmpty)
          TextButton(
            onPressed: widget.onClear,
            child: const Text('Show all stations'),
          ),
      ],
    );
  }
}

class _Stop extends ConsumerStatefulWidget {
  const _Stop({required this.station});
  final BusinessProfile station;
  @override
  ConsumerState<_Stop> createState() => _StopState();
}

class _StopState extends ConsumerState<_Stop> {
  Future<List<BusinessLocation>>? locations;
  void load() {
    final request = ref
        .read(businessServiceProvider)
        .getPublicLocations(widget.station.bizId);
    setState(() {
      locations = request;
    });
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: const Icon(HugeIconsStroke.fuelStation),
    title: Text(widget.station.businessName),
    subtitle: const Text('View branches'),
    onExpansionChanged: (open) {
      if (open && locations == null) load();
    },
    children: [
      FutureBuilder<List<BusinessLocation>>(
        future: locations,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton(
              onPressed: load,
              child: const Text('Retry locations'),
            );
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final stops =
              snapshot.requireData
                  .where(
                    (s) =>
                        s.isActive && s.businessProfileId == widget.station.id,
                  )
                  .toList()
                ..sort(
                  (a, b) => a.isPrimary == b.isPrimary
                      ? a.label.compareTo(b.label)
                      : a.isPrimary
                      ? -1
                      : 1,
                );
          if (stops.isEmpty) {
            return const ListTile(title: Text('No public outlets listed.'));
          }
          return Column(
            children: [for (final stop in stops) _Branch(stop: stop)],
          );
        },
      ),
    ],
  );
}

class _Branch extends StatelessWidget {
  const _Branch({required this.stop, this.near = false});
  final BusinessLocation stop;
  final bool near;
  Future<void> directions(BuildContext context, String url) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      /* No maps handler. */
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open directions.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final address = {
      stop.address.trim(),
      stop.city?.trim() ?? '',
      stop.region?.trim() ?? '',
    }.where((s) => s.isNotEmpty).join(', ');
    final url = stop.directionsUrl;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (near)
            Text(
              stop.businessName ?? '\u2014',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
          Text(
            stop.label.isEmpty ? '\u2014' : stop.label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          ),
          if (near)
            Text('${stop.distanceKmOrNull!.toStringAsFixed(1)} km away'),
          if (address.isNotEmpty) Text(address),
          if (url == null) const Text('Map location not provided.'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              if (url != null)
                Tooltip(
                  message: 'Directions to ${stop.label}',
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: _ink,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => directions(context, url),
                    icon: const Icon(HugeIconsStroke.location01),
                    label: const Text('Get directions'),
                  ),
                ),
              if (address.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    try {
                      await Clipboard.setData(ClipboardData(text: address));
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Could not copy address.'),
                          ),
                        );
                      }
                      return;
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Address copied.')),
                      );
                    }
                  },
                  child: const Text('Copy address'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
