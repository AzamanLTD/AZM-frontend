import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/business_ride/parcel_request.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/ride/ride_live_data.dart' show rideOutcomeUnknown;
import 'my_parcels_screen.dart';

bool canRequestParcel(RideDeparture d, DateTime now) =>
    const {'SCHEDULED', 'ACTIVE', 'DELAYED', 'BOARDING'}.contains(d.status) &&
    d.parcelRequestsOpen &&
    d.departureAt.isAfter(now) &&
    d.id.isNotEmpty;

String parcelTime(DateTime at) {
  final t = at.toUtc();
  return '${t.day}/${t.month}/${t.year} · ${rideClock(t)} Ghana time';
}

/// A taped carton on a dotted terminal-to-terminal route.
class _PackageRoute extends CustomPainter {
  const _PackageRoute(this.ink, this.paper, this.tape);
  final Color ink, paper, tape;
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = ink
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final end = size.width - 10;
    final road = Path()
      ..moveTo(10, 40)
      ..cubicTo(end * .27, -22, end * .73, 100, end, 32);
    for (final metric in road.computeMetrics()) {
      for (double i = 0; i < metric.length; i += 8) {
        canvas.drawCircle(metric.getTangentForOffset(i)!.position, 1.5, line);
      }
    }
    for (final point in [const Offset(10, 40), Offset(end, 32)]) {
      canvas.drawCircle(point, 7, line);
      canvas.drawCircle(point, 3, Paint()..color = paper);
    }
    canvas.translate(size.width / 2, 36);
    canvas.rotate(-.11);
    void face(List<Offset> pts, Color fill) {
      final shape = Path()..addPolygon(pts, true);
      canvas.drawPath(shape, Paint()..color = fill);
      canvas.drawPath(
        shape,
        line
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round,
      );
    }

    face(const [
      Offset(-29, -15),
      Offset(0, -29),
      Offset(29, -15),
      Offset(0, -1),
    ], paper);
    face(const [
      Offset(-29, -15),
      Offset(0, -1),
      Offset(0, 29),
      Offset(-29, 15),
    ], tape);
    face(const [
      Offset(0, -1),
      Offset(29, -15),
      Offset(29, 15),
      Offset(0, 29),
    ], paper);
    canvas.drawPath(
      Path()
        ..moveTo(14, -22)
        ..lineTo(-15, -8)
        ..lineTo(-15, 4),
      line..strokeWidth = 6,
    );
    canvas.drawLine(
      const Offset(10, 12),
      const Offset(20, 7),
      line..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_PackageRoute old) =>
      ink != old.ink || paper != old.paper || tape != old.tape;
}

class ParcelRequestScreen extends ConsumerStatefulWidget {
  const ParcelRequestScreen({super.key, required this.trip});
  final RideDeparture trip;
  @override
  ConsumerState<ParcelRequestScreen> createState() => _RequestState();
}

class _RequestState extends ConsumerState<ParcelRequestScreen> {
  final form = GlobalKey<FormState>();
  final contents = TextEditingController(),
      weight = TextEditingController(),
      name = TextEditingController(),
      phone = TextEditingController();
  String size = 'SMALL';
  bool fragile = false, busy = false, verify = false, uncertain = false;
  String? error;
  Map<String, dynamic>? draft;
  late final owner = ref.read(authProvider).user?.id;
  @override
  void dispose() {
    for (final c in [contents, weight, name, phone]) {
      c.dispose();
    }
    super.dispose();
  }

  void review() {
    if (!form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      error = null;
      draft = {
        'requestId': const Uuid().v4(),
        'transitTripId': widget.trip.id,
        'description': contents.text.trim(),
        'weightKg': double.parse(weight.text.trim()),
        'size': size,
        'fragile': fragile,
        'receiverName': name.text.trim(),
        'receiverPhone': phone.text.trim(),
      };
    });
  }

  Future<void> _verifyPhone() async {
    final done = await context.push<bool>(AzRoutes.verifyPhone);
    if (!mounted ||
        done != true ||
        confirmedParcelMember(ref.read(authProvider)) != owner) {
      return;
    }
    // Return to review. Verifying a number is not permission to send.
    setState(() {
      verify = false;
      error = null;
    });
  }

  Future<void> send() async {
    if (busy ||
        draft == null ||
        owner == null ||
        confirmedParcelMember(ref.read(authProvider)) != owner) {
      return;
    }
    if (!uncertain && !canRequestParcel(widget.trip, DateTime.now())) {
      setState(() => error = 'This departure has closed. Choose another trip.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      verify = false;
    });
    try {
      final saved = await ref.read(parcelRequestApiProvider).send(draft!);
      if (!mounted || confirmedParcelMember(ref.read(authProvider)) != owner) {
        return;
      }
      ref.invalidate(myParcelRequestsProvider);
      if (!{'REQUESTED', 'ACCEPTED'}.contains(saved.status)) {
        setState(() => error = 'This request is closed. Check My parcels.');
        return;
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const MyParcelsScreen()),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        verify = e is ApiException && e.code == 'PHONE_VERIFICATION_REQUIRED';
        uncertain =
            rideOutcomeUnknown(e) || (e is ApiException && e.statusCode < 400);
        error = verify
            ? 'Verify your phone before sending a parcel.'
            : uncertain
            ? 'No confirmation yet. Retry this same request or check My parcels.'
            : e is ApiException && e.code == 'TRIP_CLOSED'
            ? 'This departure has closed. Choose another trip.'
            : e is ApiException &&
                  const {
                    'PARCEL_SIZE_LIMIT',
                    'PARCEL_WEIGHT_LIMIT',
                    'PARCEL_FRAGILE_LIMIT',
                  }.contains(e.code)
            ? 'Parcel limits changed. Refresh departures to check the latest limits.'
            : e is ApiException && e.statusCode == 409
            ? 'Check My parcels before requesting again.'
            : 'Request refused. Check the details and try again.';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.trip;
    final limits = d.parcelLimits;
    final current = ref.watch(authProvider.select(confirmedParcelMember));
    if (owner != current || current == null) {
      return Scaffold(
        appBar: null,
        body: SafeArea(
          child: Column(
            children: [
              IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.maybePop(context),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                icon: const Icon(HugeIconsStroke.arrowLeft01),
              ),
              const Text('Sign in to request a parcel.'),
            ],
          ),
        ),
      );
    }
    final reviewing = draft != null;
    return PopScope(
      canPop: !busy,
      child: SettingsPage(
        title: reviewing ? 'Review parcel' : 'Send a parcel',
        upper: (context, tone, look) {
          final ink = tone.upper.textPrimary;
          return DefaultTextStyle.merge(
            style: TextStyle(
              color: ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
            child: Column(
              children: [
                Text(d.operatorName ?? '—', textAlign: TextAlign.center),
                CustomPaint(
                  size: const Size(double.infinity, 72),
                  painter: _PackageRoute(ink, tone.upperFill, tone.lowerFill),
                ),
                Row(
                  children: [
                    Expanded(child: Text(d.origin)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(d.destination, textAlign: TextAlign.end),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  parcelTime(d.departureAt),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          );
        },
        lower: (context, tone, look) {
          Widget field(
            String label,
            TextEditingController c,
            int limit, {
            TextInputType? keyboard,
            String? Function(String)? check,
          }) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextFormField(
              controller: c,
              key: ValueKey(label),
              maxLength: limit,
              keyboardType: keyboard,
              style: TextStyle(color: look.ink),
              cursorColor: look.ink,
              decoration: InputDecoration(
                labelText: label,
                labelStyle: TextStyle(color: look.quietInk),
                counterText: '',
                errorMaxLines: 3,
                filled: true,
                fillColor: tone.lowerCard,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
              validator: (v) => v == null || v.trim().isEmpty
                  ? 'Required'
                  : check?.call(v.trim()),
            ),
          );
          return Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                if (!reviewing) ...[
                  SettingsGroupTitle('What are you sending?', look: look),
                  if (limits.summary.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        limits.summary,
                        style: TextStyle(color: look.ink),
                      ),
                    ),
                  field('Contents', contents, 180),
                  LayoutBuilder(
                    builder: (context, box) {
                      final wideText =
                          MediaQuery.textScalerOf(context).scale(14) > 17;
                      return Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (label, extent) in const [
                            ('Small', 18.0),
                            ('Medium', 24.0),
                            ('Large', 30.0),
                          ])
                            Builder(
                              builder: (context) {
                                final chosen = size == label.toUpperCase();
                                final ink = chosen ? tone.lowerFill : look.ink;
                                return SizedBox(
                                  width: wideText
                                      ? box.maxWidth
                                      : (box.maxWidth - 16) / 3,
                                  child: Semantics(
                                    selected: chosen,
                                    child: TextButton(
                                      style: TextButton.styleFrom(
                                        backgroundColor: chosen
                                            ? look.ink
                                            : tone.lowerCard,
                                        foregroundColor: ink,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                          horizontal: 3,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                        ),
                                      ),
                                      onPressed:
                                          !limits.acceptsSize(
                                            label.toUpperCase(),
                                          )
                                          ? null
                                          : () => setState(
                                              () => size = label.toUpperCase(),
                                            ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            height: 32,
                                            child: Center(
                                              child: Icon(
                                                HugeIconsStroke.package,
                                                size: extent,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(label),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  field(
                    'Weight in kg',
                    weight,
                    9,
                    keyboard: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    check: (v) {
                      final n = double.tryParse(v);
                      return n == null || !n.isFinite || n <= 0 || n > 5000
                          ? 'Enter a valid weight in kilos.'
                          : n > (limits.maxWeightKg ?? 5000)
                          ? 'This parcel exceeds the weight limit.'
                          : null;
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Fragile', style: TextStyle(color: look.ink)),
                    value: fragile,
                    onChanged: limits.allowFragile
                        ? (v) => setState(() => fragile = v)
                        : null,
                  ),
                  SettingsGroupTitle('Who will collect it?', look: look),
                  field('Collector name', name, 100),
                  field(
                    'Collector phone',
                    phone,
                    25,
                    keyboard: TextInputType.phone,
                    check: (v) => parcelCollectorPhone(v) != null
                        ? null
                        : 'Enter a valid phone number.',
                  ),
                ] else ...[
                  SettingsCard(
                    tone: tone,
                    children: [
                      SettingsRow(
                        look: look,
                        icon: HugeIconsStroke.package,
                        title: contents.text.trim(),
                        subtitle:
                            '$size · ${weight.text.trim()} kg${fragile ? ' · Fragile' : ''}',
                      ),
                      SettingsRow(
                        look: look,
                        icon: HugeIconsStroke.user,
                        title: name.text.trim(),
                        subtitle: phone.text.trim(),
                      ),
                    ],
                  ),
                  SettingsNote(
                    'The operator will receive your verified contact and the collection details. Confirm you have permission to share them.',
                    look: look,
                  ),
                ],
                SettingsNote(
                  'Terminal to terminal. Bring the parcel to the station for inspection and agree the fare before handing it over. No seat is booked or payment taken.',
                  look: look,
                ),
                if (error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(error!, style: TextStyle(color: look.danger)),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 52),
                    backgroundColor: look.ink,
                    foregroundColor: tone.lowerFill,
                  ),
                  onPressed: busy
                      ? null
                      : verify
                      ? _verifyPhone
                      : reviewing
                      ? send
                      : review,
                  child: Text(
                    busy
                        ? 'Sending…'
                        : verify
                        ? 'Verify phone'
                        : uncertain
                        ? 'Retry request'
                        : reviewing
                        ? 'Send request'
                        : 'Review request',
                  ),
                ),
                if (reviewing && !uncertain)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            draft = null;
                            verify = false;
                            error = null;
                          }),
                    child: Text(
                      'Edit details',
                      style: TextStyle(color: look.ink),
                    ),
                  ),
                if (error != null)
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MyParcelsScreen(),
                      ),
                    ),
                    child: Text(
                      'My parcels',
                      style: TextStyle(color: look.ink),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
