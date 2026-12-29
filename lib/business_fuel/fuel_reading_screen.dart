import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/business_fuel/fuel_readings.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class FuelReadingLink extends StatelessWidget {
  const FuelReadingLink({
    super.key,
    required this.look,
    required this.business,
    required this.stop,
    required this.grade,
    required this.enabled,
  });
  final SettingsLook look;
  final String business, grade;
  final FuelStop stop;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: SettingsButton(
        key: const ValueKey('fuel-meters'),
        look: look,
        label: 'Meter readings',
        icon: HugeIconsStroke.fuelStation,
        onTap: !enabled
            ? null
            : () => pushWithHorizontalTransition<void>(
                context,
                _MeterScreen((
                  business: business,
                  station: stop.id,
                  grade: grade,
                )),
              ),
      ),
    ),
  );
}

class _MeterScreen extends ConsumerStatefulWidget {
  const _MeterScreen(this.scope);
  final FuelMeterKey scope;
  @override
  ConsumerState<_MeterScreen> createState() => _MeterScreenState();
}

class _MeterScreenState extends ConsumerState<_MeterScreen> {
  final _meter = TextEditingController(), _amount = TextEditingController();
  FuelMeterKey get _key => widget.scope;
  String get _unit => _key.grade == 'LPG' ? 'kg' : 'L';
  bool _busy = false, _editing = false;
  ManualFuelReading? _start;
  FuelReadingRequest? _pending;
  final _unconfirmed = <(String?, String, int), FuelReadingRequest>{};
  String? _error;

  @override
  void dispose() {
    _meter.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _edit({ManualFuelReading? start, bool editing = true, String? error}) {
    setState(() {
      _editing = editing;
      _start = start;
      _meter.text = start?.meter ?? '';
      _amount.clear();
      _error = error;
      _pending = null;
    });
  }

  Future<void> _refresh() async {
    if (_busy) return;
    try {
      final _ = await ref.refresh(fuelBoardProvider(_key.business).future);
      if (mounted) await ref.read(fuelReadingsProvider(_key).future);
    } catch (_) {
      // Errors replace the old readings and all write controls.
    }
  }

  Future<void> _review(
    List<ManualFuelReading> current,
    String station,
    String name,
    int value,
  ) async {
    if (_busy) return;
    final start = _start;
    final attempt = (start?.id, name, value);
    final request =
        _unconfirmed[attempt] ??
        FuelReadingRequest(const Uuid().v4(), name, value, start);
    final board = ref
        .read(visibleFuelBoardProvider(_key.business))
        .asData
        ?.value;
    FocusScope.of(context).unfocus();
    final ok = await AzamanConfirmSheet.show(
      context,
      title: start == null ? 'Save opening reading?' : 'Save closing reading?',
      message: [
        station,
        'Meter $name',
        'Opening · ${meterText(start?.opening ?? value)} $_unit',
        if (start != null) 'Closing · ${meterText(value)} $_unit',
        if (start != null)
          'Difference · ${meterText(value - start.opening)} $_unit',
        'This records the meter only. Stock and payments stay unchanged.',
      ].join('\n'),
      confirmLabel: 'Save reading',
      confirmKey: const Key('fuel-meter-confirm'),
    );
    if (!mounted ||
        ok != true ||
        _busy ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final access = ref.read(visibleFuelBoardProvider(_key.business));
    final readings = ref.read(fuelReadingsProvider(_key));
    if (access.isLoading ||
        readings.isLoading ||
        board == null ||
        !identical(access.asData?.value, board) ||
        !identical(current, readings.asData?.value)) {
      setState(() => _error = 'The station changed. Check the readings again.');
      return;
    }
    setState(() {
      _busy = true;
      _pending = request;
      _unconfirmed[attempt] = request;
      _error = null;
    });
    try {
      await request.send(
        BusinessApi(ref.read(apiClientProvider), _key.business),
        _key,
      );
      if (!mounted) return;
      _unconfirmed.remove(attempt);
      _edit(editing: false);
      ref.invalidate(fuelReadingsProvider(_key));
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException &&
          e is! SessionUnconfirmedException &&
          const {400, 401, 403, 404, 409, 410, 422}.contains(e.statusCode)) {
        _unconfirmed.remove(attempt);
        _edit(editing: false, error: plainError(e));
        ref.invalidate(fuelBoardProvider(_key.business));
      } else {
        // The reply may have been lost after commit. A retry must send
        // the original request and values, even after a refresh.
        setState(
          () => _error =
              'Reading not confirmed. Retry the same reading or refresh to check the records.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(visibleFuelBoardProvider(_key.business));
    final board = access.asData?.value;
    final stop = board?.stops.where((s) => s.id == _key.station).firstOrNull;
    final grade = board?.grades.where((g) => g.id == _key.grade).firstOrNull;
    final readings = ref.watch(fuelReadingsProvider(_key));
    return SettingsPage(
      title: 'Meter readings',
      onRefresh: _refresh,
      scrollKey: ValueKey((_editing, _start?.id)),
      lower: (context, tone, look) {
        if (access.isLoading || readings.isLoading) {
          return const Center(child: AzTurning(size: 26));
        }
        if (stop == null || grade == null || readings.asData == null) {
          return SettingsProblem(
            tone: tone,
            onRetry: _refresh,
            text: stop == null || grade == null
                ? 'Check your station access.'
                : plainError(readings.error),
          );
        }
        final title = '${stop.label} · ${grade.label}';
        final rows = readings.requireValue;
        final listed = stop.line(_key.grade) != null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              title,
              look: look,
              under:
                  'Manual readings in $_unit. Prices are from the board at opening.',
              error: _error,
            ),
            if (_editing)
              ..._form(tone, look, title, rows, listed)
            else ...[
              if (listed)
                StepButtons(
                  look: look,
                  label: 'Add opening reading',
                  nextKey: const Key('fuel-meter-add'),
                  onNext: () => _edit(),
                )
              else
                SettingsNote(
                  'This grade is off the board. You can still close an open meter.',
                  look: look,
                ),
              if (rows.isEmpty)
                SettingsNote('No readings recorded.', look: look),
              for (final open in [true, false])
                if (rows.any((r) => (r.closing == null) == open)) ...[
                  SettingsGroupTitle(
                    open ? 'Open meters' : 'Recent readings',
                    look: look,
                  ),
                  SettingsCard(
                    tone: tone,
                    children: [
                      for (final r in rows)
                        if ((r.closing == null) == open)
                          SettingsRow(
                            key: ValueKey('fuel-meter-${r.id}'),
                            look: look,
                            icon: HugeIconsStroke.fuelStation,
                            title: open ? 'Close ${r.meter}' : r.meter,
                            subtitle: [
                              'Opening · ${meterText(r.opening)} $_unit · ${_time(r.openedAt)}',
                              if (!open)
                                'Closing · ${meterText(r.closing!)} $_unit · ${_time(r.closedAt!)}',
                              if (!open)
                                'Dispensed · ${meterText(r.dispensed!)} $_unit',
                              'Opening price · ${cedis(r.price)} / $_unit',
                            ].join('\n'),
                            onTap: open ? () => _edit(start: r) : null,
                          ),
                    ],
                  ),
                ],
            ],
          ],
        );
      },
    );
  }

  String _time(DateTime time) =>
      '${time.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ')} GMT';

  List<Widget> _form(
    AzTwoTone tone,
    SettingsLook look,
    String title,
    List<ManualFuelReading> rows,
    bool listed,
  ) {
    final start = _start;
    final name = meterName(_meter.text);
    final value = meterValue(_amount.text);
    final stale = start == null
        ? !listed
        : !rows.any(
            (r) =>
                r.id == start.id &&
                r.opening == start.opening &&
                r.meter == start.meter &&
                r.closing == null,
          );
    final duplicate =
        start == null &&
        rows.any(
          (r) =>
              r.closing == null &&
              meterName(r.meter)?.toLowerCase() == name?.toLowerCase(),
        );
    final short = start != null && value != null && value < start.opening;
    final retry = _pending != null;
    final valid =
        name != null && value != null && !short && !stale && !duplicate;
    return [
      if (start != null)
        SettingsNote(
          'Meter ${start.meter} opened at ${meterText(start.opening)} $_unit.',
          look: look,
        ),
      if (retry)
        SettingsNote(
          '${_pending!.meter} · ${meterText(_pending!.amount)} $_unit',
          look: look,
        )
      else ...[
        if (start == null) ...[
          StepField(
            key: const Key('fuel-meter-name'),
            tone: tone,
            look: look,
            controller: _meter,
            label: 'Meter name',
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 12),
        ],
        StepField(
          key: const Key('fuel-meter-value'),
          tone: tone,
          look: look,
          controller: _amount,
          label: start == null ? 'Opening ($_unit)' : 'Closing ($_unit)',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          onChanged: () => setState(() {}),
        ),
      ],
      if (stale || duplicate)
        SettingsNote(
          'The open meters changed. Check the latest records.',
          look: look,
        )
      else if (short)
        SettingsNote(
          'The closing reading cannot be below the opening.',
          look: look,
        )
      else if (name == null && _meter.text.isNotEmpty)
        SettingsNote(
          'Use up to 24 letters, digits, spaces, dots, underscores or dashes.',
          look: look,
        )
      else if (value == null && _amount.text.isNotEmpty)
        SettingsNote('Enter up to 9 digits and 3 decimal places.', look: look),
      StepButtons(
        look: look,
        busy: _busy,
        label: retry ? 'Retry reading' : 'Review reading',
        nextKey: const Key('fuel-meter-review'),
        onNext: valid ? () => _review(rows, title, name, value) : null,
      ),
      SettingsButton(
        key: const Key('fuel-meter-back'),
        look: look,
        label: retry ? 'Check records' : 'Cancel',
        onTap: _busy
            ? null
            : () {
                _edit(editing: false);
                if (retry) ref.invalidate(fuelReadingsProvider(_key));
              },
      ),
    ];
  }
}
