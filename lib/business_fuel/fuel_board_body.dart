// lib/business_fuel/fuel_board_body.dart
// =============================================================================
// WHAT WE HAVE: one card for each station, one line for each fuel, and two
// answers on the line: "Have it" or "Finished". Nothing opens in between, so
// an attendant answers in one tap. Drivers see the answer with its age.
//
// The same body stands on the owner's page and in Work.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/business_fuel/fuel_price_history.dart';
import 'package:azaman/business_fuel/fuel_station_report.dart';
import 'package:azaman/business_fuel/fuel_steps.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// After this long a word is worth saying again.
const _worthRepeating = Duration(hours: 1);

class FuelBoardBody extends ConsumerStatefulWidget {
  const FuelBoardBody({
    super.key,
    required this.businessId,
    required this.tone,
    this.canAudit,
    this.clock = DateTime.now,
  });

  final String businessId;
  final AzTwoTone tone;
  final bool? canAudit;
  final DateTime Function() clock;

  @override
  ConsumerState<FuelBoardBody> createState() => _FuelBoardBodyState();
}

class _FuelBoardBodyState extends ConsumerState<FuelBoardBody>
    with WidgetsBindingObserver {
  /// What is on its way to the server: "station/grade/answer".
  String? _busy;
  String? _reportFor;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // "20 min ago" keeps counting while the page stays open.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(fuelBoardProvider(widget.businessId));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  FuelBoardNotifier get _board =>
      ref.read(fuelBoardProvider(widget.businessId).notifier);

  Future<void> _do(String what, Future<void> Function() act) async {
    if (_busy != null) return;
    setState(() => _busy = what);
    try {
      await act();
      if (!mounted) return;
      AzamanHaptics.confirm();
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _go(Widget page) => pushWithHorizontalTransition<Object?>(context, page);

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    final look = SettingsLook.of(tone);
    final read = ref.watch(visibleFuelBoardProvider(widget.businessId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (read.hasError && read.hasValue && !read.isLoading)
          SettingsProblem(
            tone: tone,
            text: '${plainError(read.error)} Showing the last loaded board.',
            onRetry: () => ref.invalidate(fuelBoardProvider(widget.businessId)),
          ),
        ...read.when<List<Widget>>(
          skipLoadingOnRefresh: true,
          skipError: true,
          loading: () => const [
            Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: AzTurning(size: 26)),
            ),
          ],
          error: (e, _) => [
            SettingsProblem(
              tone: tone,
              text: plainError(e),
              onRetry: () async =>
                  ref.invalidate(fuelBoardProvider(widget.businessId)),
            ),
          ],
          data: (all) => all.stops.isEmpty
              ? [
                  SettingsNote(
                    'No station yet. Add one under Your place, then say here '
                    'what it has.',
                    look: look,
                  ),
                ]
              : [
                  if (!read.hasError && !read.isLoading)
                    FuelStationReport(
                      boards: all,
                      tone: tone,
                      now: widget.clock(),
                      expanded: _reportFor == widget.businessId,
                      onToggle: _busy != null
                          ? null
                          : () {
                              final opening = _reportFor != widget.businessId;
                              setState(
                                () => _reportFor = opening
                                    ? widget.businessId
                                    : null,
                              );
                              if (opening) {
                                ref.invalidate(
                                  fuelBoardProvider(widget.businessId),
                                );
                              }
                            },
                    ),
                  for (final stop in all.stops) ..._stop(tone, look, all, stop),
                  if (widget.canAudit ??
                      ref
                              .watch(fuelAuditAccess(widget.businessId))
                              .asData
                              ?.value ==
                          true)
                    SettingsButton(
                      key: const ValueKey('fuel-price-history'),
                      look: look,
                      icon: HugeIconsStroke.clock01,
                      label: 'Price history',
                      onTap: () =>
                          _go(FuelPriceHistory(businessId: widget.businessId)),
                    ),
                  SettingsNote(
                    'Drivers see this with its age. After $kFuelWordHours hours '
                    'without a word it says "Not confirmed".',
                    look: look,
                  ),
                ],
        ),
      ],
    );
  }

  List<Widget> _stop(
    AzTwoTone tone,
    SettingsLook look,
    FuelBoards all,
    FuelStop stop,
  ) {
    final now = widget.clock();
    final missing = [
      for (final g in all.grades)
        if (!stop.board.any((l) => l.grade == g.id)) g,
    ];
    final oldest = stop.oldest;
    return [
      SettingsGroupTitle(stop.label, look: look),
      if (stop.board.isNotEmpty)
        SettingsCard(
          tone: tone,
          children: [
            for (final line in stop.board)
              _Line(
                look: look,
                stop: stop.id,
                line: line,
                now: now,
                busy: _busy,
                onSay: (have) => _do(
                  '${stop.id}/${line.grade}/$have',
                  () => _board.say(stop.id, line.grade, have: have),
                ),
                onOpen: () => _go(
                  FuelPriceStep(
                    businessId: widget.businessId,
                    stop: stop,
                    line: line,
                    stations: all.everyStation
                        ? all.selling(line.grade)
                        : {stop.id},
                  ),
                ),
              ),
          ],
        ),
      if (oldest != null && now.difference(oldest) >= _worthRepeating) ...[
        const SizedBox(height: 10),
        SettingsButton(
          key: ValueKey('fuel-right-${stop.id}'),
          look: look,
          solid: true,
          icon: HugeIconsStroke.tick02,
          label: 'All of this is still right',
          busy: _busy == '${stop.id}/right',
          onTap: () =>
              _do('${stop.id}/right', () => _board.stillRight(stop.id)),
        ),
      ],
      if (missing.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
          child: Text(
            stop.board.isEmpty
                ? 'What do you sell here?'
                : 'Do you sell anything else?',
            style: TextStyle(color: look.groundInk, fontSize: 14),
          ),
        ),
        StepChips(
          tone: tone,
          keyName: 'fuel-add-${stop.id}',
          all: [for (final g in missing) g.label],
          chosen: (_) => false,
          onTap: (label) => _go(
            FuelAddStep(
              businessId: widget.businessId,
              stop: stop,
              grade: missing.firstWhere((g) => g.label == label),
            ),
          ),
        ),
      ],
      const SizedBox(height: 12),
    ];
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.look,
    required this.stop,
    required this.line,
    required this.now,
    required this.busy,
    required this.onSay,
    required this.onOpen,
  });

  final SettingsLook look;
  final String stop;
  final FuelLine line;
  final DateTime now;
  final String? busy;
  final ValueChanged<bool> onSay;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final state = line.stateAt(now);
    final price = line.priceText;
    // The station is told its own last word, however old it is.
    final words = state == FuelState.notConfirmed && line.said != null
        ? '${line.said! ? 'You had it' : 'It was finished'}, '
              '${fuelAge(line.saidAt, now)}. Is that still so?'
        : [line.wordsAt(now), ?line.saidBy].join(', by ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Semantics(
              button: true,
              hint: 'Price, and whether you sell it',
              child: InkWell(
                key: ValueKey('fuel-open-$stop-${line.grade}'),
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  AzamanHaptics.nav();
                  onOpen();
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          line.label,
                          style: TextStyle(
                            color: look.ink,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              price ?? 'Add a price',
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                color: price == null ? look.quietInk : look.ink,
                                fontSize: price == null ? 14 : 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (price != null)
                              Text(
                                line.priceNoteAt(now),
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  color: look.quietInk,
                                  fontSize: 12.5,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      ExcludeSemantics(
                        child: Icon(
                          HugeIconsStroke.arrowRight01,
                          size: 16,
                          color: look.quietInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 10, right: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                words,
                key: ValueKey('fuel-words-$stop-${line.grade}'),
                style: TextStyle(
                  color: look.quietInk,
                  fontSize: 13.5,
                  height: 1.35,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Row(
              children: [
                _answer(true, 'Have it', state == FuelState.available),
                const SizedBox(width: 8),
                _answer(false, 'Finished', state == FuelState.finished),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _answer(bool have, String label, bool chosen) => Expanded(
    child: Semantics(
      selected: chosen,
      child: SettingsButton(
        key: ValueKey('fuel-$stop-${line.grade}-${have ? 'have' : 'finished'}'),
        look: look,
        solid: chosen,
        icon: chosen ? HugeIconsStroke.tick02 : null,
        label: label,
        busy: busy == '$stop/${line.grade}/$have',
        onTap: () => onSay(have),
      ),
    ),
  );
}
