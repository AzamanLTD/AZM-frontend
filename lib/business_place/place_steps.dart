// lib/business_place/place_steps.dart
// =============================================================================
// THE QUESTIONS ABOUT THE PLACE, one at a time:
//
//   FactStep        one line of text: the name, the phone, a few words
//   WhereSteps      the address, then the pin on the map; for a new branch its
//                   name comes first, unless it is the first one
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_place/place_data.dart';
import 'package:azaman/config.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/nearby_location_resolver.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class FactStep extends ConsumerStatefulWidget {
  const FactStep({
    super.key,
    required this.businessId,
    required this.title,
    required this.asks,
    required this.label,
    required this.send,
    this.under,
    this.now,
    this.start,
    this.least = 0,
    this.lines = 1,
    this.keyboard,
    this.capitals = TextCapitalization.sentences,
  });

  final String businessId;
  final String title;
  final String asks;
  final String label;
  final Future<void> Function(PlaceApi api, String typed) send;
  final String? under;
  final String? now;

  /// Offered in the field when there is nothing yet.
  final String? start;

  /// How many letters it needs; 0 when it may be taken away.
  final int least;
  final int lines;
  final TextInputType? keyboard;
  final TextCapitalization capitals;

  @override
  ConsumerState<FactStep> createState() => _FactStepState();
}

class _FactStepState extends ConsumerState<FactStep> with SavesOnce {
  late final _typed = TextEditingController(text: widget.now ?? widget.start);

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  String get _text => _typed.text.trim();
  bool get _ready =>
      _text.length >= widget.least && _text != (widget.now ?? '');

  void _save() => save(
    () => widget.send(ref.read(placeApiProvider(widget.businessId)), _text),
    after: () => readPlaceAgain(ref, widget.businessId),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SettingsPage(
      title: widget.title,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            widget.asks,
            look: look,
            under: widget.under,
            error: error,
            errorKey: const ValueKey('fact-error'),
          ),
          StepField(
            key: const ValueKey('fact'),
            tone: tone,
            look: look,
            controller: _typed,
            label: widget.label,
            lines: widget.lines,
            keyboard: widget.keyboard,
            capitals: widget.capitals,
            autofocus: true,
            onChanged: () => setState(() => error = null),
            onDone: widget.lines == 1 && _ready ? _save : null,
          ),
          StepButtons(
            nextKey: const ValueKey('fact-save'),
            look: look,
            label: 'Save',
            busy: busy,
            onNext: _ready ? _save : null,
          ),
        ],
      ),
    ),
  );
}

/// Where the phone is now; throws, in words, when it cannot say.
typedef FindMe = Future<LatLng> Function();

Future<LatLng> _findMe() async {
  final at = await const PlatformNearbyLocationResolver().resolve();
  return LatLng(at.latitude, at.longitude);
}

/// Stands in for the platform map in tests.
typedef PinMap =
    Widget Function(LatLng at, ValueChanged<LatLng> moved, bool dark);

enum _Where { name, address, pin }

class WhereSteps extends ConsumerStatefulWidget {
  /// A new branch. [first] has no name to choose: it is the main one.
  const WhereSteps.add({
    super.key,
    required this.businessId,
    required this.word,
    this.first = false,
    this.findMe = _findMe,
    this.map,
  }) : branch = null;

  /// Where an existing branch is, corrected.
  const WhereSteps.correct({
    super.key,
    required this.businessId,
    required this.word,
    required Branch this.branch,
    this.findMe = _findMe,
    this.map,
  }) : first = false;

  final String businessId;

  /// "branch" or "station".
  final String word;
  final Branch? branch;
  final bool first;
  final FindMe findMe;
  final PinMap? map;

  @override
  ConsumerState<WhereSteps> createState() => _WhereStepsState();
}

class _WhereStepsState extends ConsumerState<WhereSteps> with SavesOnce {
  /// Accra, where the map opens when nothing better is known.
  static const _accra = LatLng(5.6037, -0.1870);

  late final _name = TextEditingController();
  late final _address = TextEditingController(text: widget.branch?.address);
  late LatLng? _pin = (widget.branch?.onMap ?? false)
      ? LatLng(widget.branch!.latitude!, widget.branch!.longitude!)
      : null;
  bool _finding = false;
  late _Where _step = _order.first;

  List<_Where> get _order => [
    if (widget.branch == null && !widget.first) _Where.name,
    _Where.address,
    _Where.pin,
  ];

  bool get _last => _step == _order.last;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _here() async {
    if (_finding) return;
    setState(() {
      _finding = true;
      error = null;
    });
    LatLng? at;
    try {
      at = await widget.findMe();
    } catch (_) {
      // Said below.
    }
    if (!mounted) return;
    setState(() {
      _finding = false;
      if (at == null) {
        error = _hasMap
            ? 'Your phone did not say where it is. Turn its location on, or '
                  'move the map to the place yourself.'
            : 'Your phone did not say where it is. Turn its location on and '
                  'try again.';
      } else {
        AzamanHaptics.confirm();
        _pin = at;
      }
    });
  }

  void _next() {
    if (!_last) {
      setState(() {
        error = null;
        _step = _order[_order.indexOf(_step) + 1];
      });
      return;
    }
    final api = ref.read(placeApiProvider(widget.businessId));
    final Json fields = {
      'address': _address.text.trim(),
      if (_pin case final at?) ...{
        'latitude': double.parse(at.latitude.toStringAsFixed(6)),
        'longitude': double.parse(at.longitude.toStringAsFixed(6)),
      },
    };
    final branch = widget.branch;
    save(
      () => branch != null
          ? api.changeBranch(branch.id, fields)
          : api.addBranch({
              'label': widget.first ? 'Main ${widget.word}' : _name.text.trim(),
              ...fields,
              if (widget.first) 'isPrimary': true,
            }),
      done: branch != null
          ? 'Saved.'
          : _pin == null
          ? 'Added. Put it on the map when you are there.'
          : 'Added. People near you can find it.',
      after: () => readPlaceAgain(ref, widget.businessId),
    );
  }

  void _back() => setState(() {
    error = null;
    _step = _order[_order.indexOf(_step) - 1];
  });

  /// Google's map closes the app in a build that has no key for it.
  bool get _hasMap => widget.map != null || AppConfig.mapsConfigured;

  bool get _ready => switch (_step) {
    _Where.name => _name.text.trim().length >= 2,
    _Where.address => _address.text.trim().length >= 3,
    _Where.pin => !_finding,
  };

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && _step == _order.first,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !busy) _back();
    },
    child: SettingsPage(
      title: widget.branch?.name ?? 'Add a ${widget.word}',
      lower: (context, tone, look) => StepSlider(
        step: _step.index,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              switch (_step) {
                _Where.name => 'What do you call it?',
                _Where.address => 'What is the address?',
                _Where.pin => 'Where is it on the map?',
              },
              look: look,
              under: switch (_step) {
                _Where.name => 'For example Osu, or Airport',
                _Where.address =>
                  'As you would tell a driver: the street, the area, what it '
                      'is near.',
                _Where.pin =>
                  _pin == null
                      ? (_hasMap
                            ? 'People near you find you by this.'
                            : 'People near you find you by this. Stand at '
                                  'your door and press the button.')
                      : _hasMap
                      ? 'Move the map until the pin stands on the door.'
                      : 'Your place is where you are standing now.',
              },
              error: error,
              errorKey: const ValueKey('where-error'),
            ),
            ...switch (_step) {
              _Where.name => [_field(tone, look, 'where-name', _name, 'Name')],
              _Where.address => [
                _field(tone, look, 'where-address', _address, 'Address'),
              ],
              _Where.pin => _pinned(tone, look),
            },
            StepButtons(
              nextKey: const ValueKey('where-next'),
              look: look,
              label: !_last
                  ? 'Next'
                  : _pin == null && widget.branch == null
                  ? 'Later'
                  : 'Save',
              busy: busy,
              onBack: _step == _order.first ? null : _back,
              onNext: _ready ? _next : null,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _field(
    AzTwoTone tone,
    SettingsLook look,
    String key,
    TextEditingController c,
    String label,
  ) => StepField(
    key: ValueKey(key),
    tone: tone,
    look: look,
    controller: c,
    label: label,
    autofocus: true,
    onChanged: () => setState(() => error = null),
    onDone: _ready ? _next : null,
  );

  List<Widget> _pinned(AzTwoTone tone, SettingsLook look) {
    final at = _pin ?? _accra;
    final dark = tone.lower.background.computeLuminance() < 0.4;
    return [
      SettingsButton(
        key: const ValueKey('where-here'),
        look: look,
        icon: HugeIconsStroke.gps01,
        label: _finding ? 'Looking…' : 'Use where I am now',
        onTap: _finding || busy ? null : _here,
      ),
      if (_hasMap) const SizedBox(height: 12),
      if (_hasMap)
        ClipRSuperellipse(
          borderRadius: BorderRadius.circular(30),
          child: SizedBox(
            height: 300,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child:
                      widget.map?.call(at, _moved, dark) ??
                      _Map(key: ValueKey(_finding), at: at, moved: _moved),
                ),
                // The point of the pin is the middle of the map.
                IgnorePointer(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 44),
                    child: Opacity(
                      opacity: _pin == null ? 0.45 : 1,
                      child: const Icon(
                        HugeIconsSolid.location01,
                        size: 44,
                        color: Color(0xffd23b2c),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  void _moved(LatLng at) => setState(() {
    error = null;
    _pin = at;
  });
}

/// The real map. It tells where its middle is once a finger has moved it: the
/// place it opens on is not an answer.
class _Map extends StatefulWidget {
  const _Map({super.key, required this.at, required this.moved});

  final LatLng at;
  final ValueChanged<LatLng> moved;

  @override
  State<_Map> createState() => _MapState();
}

class _MapState extends State<_Map> {
  late LatLng _middle = widget.at;

  @override
  Widget build(BuildContext context) => GoogleMap(
    initialCameraPosition: CameraPosition(target: widget.at, zoom: 16.5),
    mapToolbarEnabled: false,
    zoomControlsEnabled: false,
    myLocationButtonEnabled: false,
    rotateGesturesEnabled: false,
    tiltGesturesEnabled: false,
    // The map takes the finger, not the page around it.
    gestureRecognizers: const {
      Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
    },
    onCameraMove: (c) => _middle = c.target,
    onCameraIdle: () {
      final moved =
          (_middle.latitude - widget.at.latitude).abs() > 0.000005 ||
          (_middle.longitude - widget.at.longitude).abs() > 0.000005;
      if (moved) widget.moved(_middle);
    },
  );
}
