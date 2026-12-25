// lib/business_ride/vehicle_steps.dart
// =============================================================================
// A VEHICLE, ONE QUESTION AT A TIME
//
//   kind     coach, minibus, people carrier or car
//   name     make and model
//   plate    the number plate
//   seats    how many people it carries; the drawn seats answer it when there
//            are any
//
// Adding asks all four and saves once, at the end. Correcting opens on the one
// thing that was tapped and saves that.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/vehicle_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum VehicleQuestion { kind, name, plate, seats, driver }

class VehicleSteps extends ConsumerStatefulWidget {
  const VehicleSteps.add({super.key, required this.businessId})
    : vehicle = null,
      only = null;

  const VehicleSteps.correct({
    super.key,
    required this.businessId,
    required Vehicle this.vehicle,
    required VehicleQuestion this.only,
  });

  final String businessId;
  final Vehicle? vehicle;

  /// The one thing being corrected; null when adding.
  final VehicleQuestion? only;

  @override
  ConsumerState<VehicleSteps> createState() => _VehicleStepsState();
}

class _VehicleStepsState extends ConsumerState<VehicleSteps> {
  static const _order = [
    VehicleQuestion.kind,
    VehicleQuestion.name,
    VehicleQuestion.plate,
    VehicleQuestion.seats,
  ];

  late VehicleQuestion _step = widget.only ?? _order.first;
  late String? _kind = widget.vehicle?.type;
  late final _make = TextEditingController(text: widget.vehicle?.make);
  late final _model = TextEditingController(text: widget.vehicle?.model);
  late final _plate = TextEditingController(text: widget.vehicle?.plate);
  late final _seats = TextEditingController(
    text: widget.vehicle?.seats?.toString(),
  );
  late final _driver = TextEditingController(text: widget.vehicle?.driverName);
  late final _phone = TextEditingController(text: widget.vehicle?.driverPhone);
  bool _busy = false;
  String? _error;

  bool get _adding => widget.vehicle == null;

  @override
  void dispose() {
    for (final c in [_make, _model, _plate, _seats, _driver, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _answered => switch (_step) {
    VehicleQuestion.kind => _kind != null,
    VehicleQuestion.name => _make.text.trim().isNotEmpty,
    VehicleQuestion.plate => _plate.text.trim().length >= 3,
    VehicleQuestion.seats => (int.tryParse(_seats.text) ?? 0) > 0,
    VehicleQuestion.driver => true,
  };

  Map<String, dynamic> _fields(VehicleQuestion q) => switch (q) {
    VehicleQuestion.kind => {'type': _kind},
    VehicleQuestion.name => {
      'make': _make.text.trim(),
      'model': _model.text.trim(),
    },
    VehicleQuestion.plate => {'licensePlate': _plate.text.trim()},
    VehicleQuestion.seats => {'capacity': int.parse(_seats.text)},
    VehicleQuestion.driver => {
      'driverName': _driver.text.trim(),
      'driverPhone': _phone.text.trim(),
    },
  };

  void _back() => setState(() {
    _error = null;
    _step = _order[_order.indexOf(_step) - 1];
  });

  void _next() {
    if (!_answered || _busy) return;
    if (_adding && _step != _order.last) {
      setState(() {
        _error = null;
        _step = _order[_order.indexOf(_step) + 1];
      });
      return;
    }
    _save();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(vehicleApiProvider(widget.businessId));
    final v = widget.vehicle;
    try {
      _adding
          ? await api.add({for (final q in _order) ..._fields(q)})
          : await api.correct(v!, _fields(_step));
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      // After a lost answer, or another person's save, only the server knows.
      _readAgain();
      final code = e is ApiException ? e.code : null;
      setState(() {
        _busy = false;
        _error = plainError(e);
        // Go back to the question the server could not accept.
        if (_adding && code != null) {
          _step = switch (code) {
            'PLATE_TAKEN' ||
            'PLATE_INVALID' ||
            'PLATE_REQUIRED' => VehicleQuestion.plate,
            'VEHICLE_TYPE_INVALID' => VehicleQuestion.kind,
            'VEHICLE_FIELD_INVALID' => VehicleQuestion.name,
            _ => _step,
          };
        }
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    _readAgain();
    say(context, _adding ? 'The vehicle is added.' : 'Saved.');
    Navigator.of(context).pop();
  }

  void _readAgain() {
    ref.invalidate(vehiclesProvider(widget.businessId));
    if (widget.vehicle case final v?) {
      ref.invalidate(vehiclePageProvider((widget.businessId, v.id)));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && (!_adding || _step == _order.first),
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_busy) _back();
    },
    child: SettingsPage(
      title: widget.vehicle?.name ?? 'Add a vehicle',
      lower: (context, tone, look) => StepSlider(
        step: _step.index,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _title(look),
            ..._answers(tone, look),
            StepButtons(
              nextKey: const ValueKey('vehicle-next'),
              look: look,
              label: !_adding
                  ? 'Save'
                  : _step == _order.last
                  ? 'Add the vehicle'
                  : 'Next',
              busy: _busy,
              onBack: _adding && _step != _order.first ? _back : null,
              onNext: _answered ? _next : null,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _title(SettingsLook look) => StepQuestion(
    switch (_step) {
      VehicleQuestion.kind => 'What kind of vehicle is it?',
      VehicleQuestion.name => 'Which one is it?',
      VehicleQuestion.plate => 'What is the number plate?',
      VehicleQuestion.seats => 'How many passengers does it carry?',
      VehicleQuestion.driver => 'Who usually drives it?',
    },
    look: look,
    error: _error,
    errorKey: const ValueKey('vehicle-error'),
  );

  List<Widget> _answers(AzTwoTone tone, SettingsLook look) => switch (_step) {
    VehicleQuestion.kind => [
      for (final (key, label) in vehicleKinds)
        ChoiceCard(
          key: ValueKey('vehicle-kind-$key'),
          tone: tone,
          title: label,
          chosen: _kind == key,
          onTap: () => setState(() => _kind = key),
        ),
    ],
    VehicleQuestion.name => [
      _field(tone, look, 'vehicle-make', _make, 'Make, for example Toyota'),
      const SizedBox(height: 10),
      _field(
        tone,
        look,
        'vehicle-model',
        _model,
        'Model, for example Voxy',
        last: true,
      ),
    ],
    VehicleQuestion.plate => [
      _field(
        tone,
        look,
        'vehicle-plate',
        _plate,
        'For example GT 1234-24',
        capitals: TextCapitalization.characters,
        last: true,
      ),
    ],
    VehicleQuestion.seats => [
      _field(
        tone,
        look,
        'vehicle-seats',
        _seats,
        'Seats, without the driver’s',
        keyboard: TextInputType.number,
        only: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        last: true,
      ),
    ],
    VehicleQuestion.driver => [
      _field(tone, look, 'vehicle-driver', _driver, 'Name'),
      const SizedBox(height: 10),
      _field(
        tone,
        look,
        'vehicle-driver-phone',
        _phone,
        'Phone',
        keyboard: TextInputType.phone,
        last: true,
      ),
      SettingsNote(
        'Passengers see this on their ticket. For one trip, choose the driver '
        'on the trip.',
        look: look,
      ),
    ],
  };

  Widget _field(
    AzTwoTone tone,
    SettingsLook look,
    String key,
    TextEditingController controller,
    String label, {
    TextCapitalization capitals = TextCapitalization.words,
    TextInputType? keyboard,
    List<TextInputFormatter>? only,
    bool last = false,
  }) => StepField(
    key: ValueKey(key),
    tone: tone,
    look: look,
    controller: controller,
    label: label,
    capitals: capitals,
    keyboard: keyboard,
    only: only,
    onChanged: () => setState(() => _error = null),
    onDone: last ? _next : null,
  );
}
