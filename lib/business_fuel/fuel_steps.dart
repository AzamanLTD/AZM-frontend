// lib/business_fuel/fuel_steps.dart
// =============================================================================
// ONE QUESTION EACH: is there any of this fuel, and what does it cost.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/business_fuel/fuel_reading_screen.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

// An editor can still be open when a refresh narrows the station list.
bool _hasStation(
  WidgetRef ref,
  String businessId,
  String stop,
  String grade, {
  bool adding = false,
  Set<String>? bulk,
}) {
  final boards = ref.watch(visibleFuelBoardProvider(businessId)).valueOrNull;
  return boards?.allows(stop, grade: grade, adding: adding, bulk: bulk) ??
      false;
}

Widget _unavailable() => SettingsPage(
  title: 'Fuel and prices',
  lower: (context, tone, look) => SettingsNote(
    'Go back and check which stations you can manage.',
    look: look,
  ),
);

/// A fuel this station had not named yet.
class FuelAddStep extends ConsumerStatefulWidget {
  const FuelAddStep({
    super.key,
    required this.businessId,
    required this.stop,
    required this.grade,
  });

  final String businessId;
  final FuelStop stop;
  final FuelGrade grade;

  @override
  ConsumerState<FuelAddStep> createState() => _FuelAddStepState();
}

class _FuelAddStepState extends ConsumerState<FuelAddStep> with SavesOnce {
  bool? _have;

  void _say(bool have) {
    if (busy) return;
    _have = have;
    save(
      () => ref
          .read(fuelBoardProvider(widget.businessId).notifier)
          .say(widget.stop.id, widget.grade.id, have: have, adding: true),
      done: have
          ? 'Drivers now see that you have it.'
          : 'Drivers now see that it is finished.',
    );
  }

  @override
  Widget build(BuildContext context) =>
      !_hasStation(
        ref,
        widget.businessId,
        widget.stop.id,
        widget.grade.id,
        adding: true,
      )
      ? _unavailable()
      : SettingsPage(
          title: widget.grade.label,
          lower: (context, tone, look) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StepQuestion(
                'Is there any now?',
                look: look,
                under: widget.stop.label,
                error: error,
              ),
              for (final (have, title) in const [
                (true, 'Yes, we have it'),
                (false, 'No, it is finished'),
              ])
                ChoiceCard(
                  key: ValueKey('fuel-is-${have ? 'have' : 'finished'}'),
                  tone: tone,
                  title: title,
                  chosen: busy && _have == have,
                  note: busy && _have == have ? 'Saving' : null,
                  onTap: () => _say(have),
                ),
              FuelReadingLink(
                look: look,
                business: widget.businessId,
                stop: widget.stop,
                grade: widget.grade.id,
                enabled: !busy,
              ),
            ],
          ),
        );
}

/// The price of one fuel at one station, or at all of them.
class FuelPriceStep extends ConsumerStatefulWidget {
  const FuelPriceStep({
    super.key,
    required this.businessId,
    required this.stop,
    required this.line,
    required this.stations,
  });

  final String businessId;
  final FuelStop stop;
  final FuelLine line;

  /// Snapshot of the stations that would receive a bulk price.
  final Set<String> stations;

  @override
  ConsumerState<FuelPriceStep> createState() => _FuelPriceStepState();
}

class _FuelPriceStepState extends ConsumerState<FuelPriceStep> with SavesOnce {
  late final _typed = TextEditingController(text: widget.line.price ?? '');
  bool _all = false;

  FuelBoardNotifier get _board =>
      ref.read(fuelBoardProvider(widget.businessId).notifier);

  String get _fuel => widget.line.label.toLowerCase();

  /// "15.50", or null while what is typed is no price.
  String? get _price {
    final p = twoPlaces(_typed.text);
    return p == null || (double.tryParse(p) ?? 0) <= 0 ? null : p;
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _save() {
    final price = _price;
    if (price == null) return;
    save(
      () => _all
          ? _board.priceEverywhere(
              widget.stop.id,
              widget.line.grade,
              price,
              widget.stations,
            )
          : _board.price(widget.stop.id, widget.line.grade, price),
      done: _all ? 'Saved for all your stations.' : 'Saved.',
    );
  }

  Future<void> _drop() async {
    final sure = await AzamanConfirmSheet.show(
      context,
      title: 'Not sold at ${widget.stop.label}?',
      message:
          'Drivers no longer see $_fuel for this station. You can add it '
          'again at any time.',
      confirmLabel: 'Yes, take it off',
      cancelLabel: 'Keep it',
    );
    if (sure != true || !mounted) return;
    await save(
      () => _board.drop(widget.stop.id, widget.line.grade),
      done: 'Taken off.',
    );
  }

  @override
  Widget build(BuildContext context) =>
      !_hasStation(
        ref,
        widget.businessId,
        widget.stop.id,
        widget.line.grade,
        bulk: widget.stations.length > 1 ? widget.stations : null,
      )
      ? _unavailable()
      : SettingsPage(
          title: widget.line.label,
          lower: (context, tone, look) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StepQuestion(
                'What does a ${widget.line.unit} cost?',
                look: look,
                under: widget.stop.label,
                error: error,
                errorKey: const ValueKey('fuel-price-error'),
              ),
              StepField(
                key: const ValueKey('fuel-price'),
                tone: tone,
                look: look,
                controller: _typed,
                label: 'Price',
                prefix: 'GH₵ ',
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                only: [cedisTyped],
                autofocus: widget.line.price == null,
                size: 24,
                onChanged: () => setState(() {}),
                onDone: _save,
              ),
              if (widget.stations.length > 1) ...[
                const SizedBox(height: 14),
                StepChips(
                  tone: tone,
                  keyName: 'fuel-where',
                  all: const ['Only here', 'At all my stations'],
                  chosen: (one) => _all == (one != 'Only here'),
                  onTap: (one) => setState(() => _all = one != 'Only here'),
                ),
              ],
              StepButtons(
                look: look,
                label: 'Save the price',
                busy: busy,
                nextKey: const ValueKey('fuel-price-save'),
                onNext: _price == null ? null : _save,
              ),
              if (widget.line.price != null)
                SettingsButton(
                  key: const ValueKey('fuel-price-off'),
                  look: look,
                  label: 'Show no price',
                  onTap: busy
                      ? null
                      : () => save(
                          () => _board.price(
                            widget.stop.id,
                            widget.line.grade,
                            null,
                          ),
                          done: 'Drivers see no price now.',
                        ),
                ),
              const SizedBox(height: 10),
              SettingsButton(
                key: const ValueKey('fuel-drop'),
                look: look,
                label: 'We do not sell this here',
                ink: look.danger,
                onTap: busy ? null : _drop,
              ),
              if (!_all)
                FuelReadingLink(
                  look: look,
                  business: widget.businessId,
                  stop: widget.stop,
                  grade: widget.line.grade,
                  enabled: !busy,
                ),
            ],
          ),
        );
}
