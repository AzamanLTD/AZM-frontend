import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/step_kit.dart' show say;
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_ride/seat_plan.dart';
import 'package:azaman/business_ride/vehicle_data.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';

class SeatPlanScreen extends ConsumerStatefulWidget {
  const SeatPlanScreen({
    super.key,
    required this.businessId,
    required this.vehicle,
    required this.initial,
  });
  final String businessId;
  final Vehicle vehicle;
  final SeatPlan initial;
  @override
  ConsumerState<SeatPlanScreen> createState() => _SeatPlanState();
}

class _SeatPlanState extends ConsumerState<SeatPlanScreen> {
  late SeatPlan plan = widget.initial;
  final history = <SeatPlan>[];
  bool saving = false;
  bool _accountChanged = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(authProvider.select((session) => session.user?.id), (
      _,
      _,
    ) {
      if (mounted) setState(() => _accountChanged = true);
    });
  }

  bool reload = false;
  String? problem;

  void _edit(SeatPlan? next) {
    if (saving || reload || next == plan) return;
    setState(() {
      if (next == null) {
        problem =
            'Keep blocked seats in the layout and use each seat number only once.';
        return;
      }
      problem = null;
      if (history.length == 32) history.removeAt(0);
      history.add(plan);
      plan = next;
    });
  }

  Future<void> _review() async {
    if (saving || reload || plan.count == 0) return;
    final reviewed = plan;
    final target = (widget.businessId, widget.vehicle.id);
    final client = ref.read(apiClientProvider);
    final kept = plan.layout
        .where(SeatPlan.sells)
        .map((e) => e['seatId'])
        .toSet();
    final lost = widget.initial.layout
        .where(SeatPlan.sells)
        .map((e) => e['seatId'])
        .where((id) => !kept.contains(id))
        .toList();
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Review seat changes',
      message:
          '${widget.vehicle.name}\n${widget.initial.count} seats → ${reviewed.count} seats\n${reviewed.rows} rows, ${reviewed.cols} columns.\n\n'
          '${lost.isEmpty ? "" : "Seats removed: ${lost.take(8).join(', ')}${lost.length > 8 ? ' and ${lost.length - 8} more' : ''}.\n\n"}'
          'Every departure on this vehicle uses this layout. The server checks bookings before saving.',
      confirmLabel: 'Save layout',
      cancelLabel: 'Keep editing',
      confirmKey: const Key('seat-confirm'),
    );
    if (!mounted ||
        yes != true ||
        saving ||
        plan != reviewed ||
        _accountChanged ||
        target != (widget.businessId, widget.vehicle.id) ||
        !identical(client, ref.read(apiClientProvider))) {
      return;
    }
    if (ref
            .read(handsProvider(widget.businessId))
            .asData
            ?.value
            .can('transit.fleet.manage') !=
        true) {
      return;
    }
    setState(() {
      saving = true;
      problem = null;
    });
    try {
      await ref
          .read(vehicleApiProvider(widget.businessId))
          .savePlan(widget.vehicle.id, reviewed);
      if (!mounted) return;
      if (_accountChanged) {
        setState(() => saving = false);
        return;
      }
      say(context, 'Seat layout saved.');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        reload =
            e is! ApiException ||
            e.statusCode >= 500 ||
            e.statusCode == 403 ||
            e.code == 'SEAT_MAP_CHANGED' ||
            e.statusCode == 0;
        problem = e is ApiException && e.code == 'SEAT_MAP_CHANGED'
            ? 'The layout changed while you were editing. Reopen it to review the current seats.'
            : reload
            ? 'Save unconfirmed. Reopen the vehicle to check its current seats.'
            : plainError(e);
      });
    }
  }

  Widget _dimension(String name, int n, int dr, int dc, Color ink) {
    Widget step(int by) {
      final r = plan.rows + by * dr, c = plan.cols + by * dc;
      return IconButton(
        tooltip: '${by < 0 ? "Remove" : "Add"} ${dr == 1 ? "row" : "column"}',
        color: ink,
        icon: Text(by < 0 ? '−' : '+', style: const TextStyle(fontSize: 21)),
        onPressed: SeatPlan.fits(r, c) ? () => _edit(plan.resize(r, c)) : null,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          style: TextStyle(color: ink, fontWeight: FontWeight.w600),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            step(-1),
            Text(
              '$n',
              style: TextStyle(color: ink, fontWeight: FontWeight.bold),
            ),
            step(1),
          ],
        ),
      ],
    );
  }

  Widget _place(int row, int col, SettingsLook look) {
    final cell = plan.at(row, col);
    final id = cell['seatId'] as String;
    final blocked = SeatPlan.blocked(cell);
    final kind = SeatPlan.kind(cell);
    final empty = kind == 'NONE', aisle = kind == 'AISLE';
    final description = blocked
        ? 'Blocked'
        : empty
        ? 'Space'
        : aisle
        ? 'Aisle'
        : 'Window';
    final ink = empty
        ? look.groundInk
        : aisle
        ? look.onSolid
        : look.solid;
    return Semantics(
      label: '$id, $description',
      button: true,
      enabled: !blocked && !saving && !reload,
      onTap: blocked || saving || reload
          ? null
          : () => _edit(plan.cycle(row, col)),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            color: empty
                ? Colors.transparent
                : aisle
                ? look.solid
                : look.onSolid,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
              side: empty
                  ? BorderSide(color: ink.withValues(alpha: .32))
                  : BorderSide.none,
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(13),
              onTap: blocked ? null : () => _edit(plan.cycle(row, col)),
              key: ValueKey('seat-$id'),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      blocked
                          ? '× $id'
                          : empty
                          ? '·'
                          : id,
                      style: TextStyle(
                        color: ink,
                        fontSize: empty ? 24 : 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allowed =
        !_accountChanged &&
        ref
                .watch(handsProvider(widget.businessId))
                .asData
                ?.value
                .can('transit.fleet.manage') ==
            true;
    return PopScope(
      canPop: !saving,
      child: SettingsPage(
        title: 'Seat layout',
        upper: (context, tone, look) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.vehicle.name,
              style: TextStyle(color: look.upperQuietInk),
            ),
            if (allowed)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                children: [
                  Text(
                    '${plan.count} seats',
                    style: TextStyle(
                      color: tone.upper.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 22,
                    ),
                  ),
                  TextButton(
                    onPressed: history.isEmpty || saving || reload
                        ? null
                        : () => setState(() {
                            plan = history.removeLast();
                            problem = null;
                          }),
                    child: const Text('Undo'),
                  ),
                  TextButton(
                    onPressed: saving || reload || plan == widget.initial
                        ? null
                        : () => _edit(widget.initial),
                    child: const Text('Reset'),
                  ),
                ],
              ),
          ],
        ),
        lower: (context, tone, look) {
          final ink = look.groundInk;
          if (!allowed) {
            return Text(
              'Fleet manager access is required. Return to the vehicle to check access.',
              style: TextStyle(color: ink),
            );
          }
          return DefaultTextStyle.merge(
            style: TextStyle(color: ink),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AbsorbPointer(
                  absorbing: saving || reload,
                  child: Column(
                    children: [
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 20,
                        children: [
                          _dimension('Rows', plan.rows, 1, 0, ink),
                          _dimension('Columns', plan.cols, 0, 1, ink),
                        ],
                      ),
                      const Text(
                        'Tap a place to switch between window, aisle and empty space.',
                      ),
                      const SizedBox(height: 16),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: ink.withValues(alpha: .055),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 14,
                            horizontal: 4,
                          ),
                          child: Column(
                            children: [
                              const Text(
                                'FRONT',
                                style: TextStyle(
                                  letterSpacing: 2,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: SizedBox(
                                  width: plan.cols * 54.0,
                                  height: (plan.rows * 54.0).clamp(54.0, 324.0),
                                  child: GridView.builder(
                                    primary: false,
                                    itemCount: plan.rows * plan.cols,
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: plan.cols,
                                        ),
                                    itemBuilder: (_, i) => _place(
                                      1 + i ~/ plan.cols,
                                      1 + i % plan.cols,
                                      look,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final (name, fill) in [
                            ('Window', look.onSolid),
                            ('Aisle', look.solid),
                            ('Space', Colors.transparent),
                          ])
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 15,
                                  height: 15,
                                  decoration: BoxDecoration(
                                    color: fill,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: ink.withValues(alpha: .45),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(name),
                              ],
                            ),
                        ],
                      ),
                      if (plan.layout.any(SeatPlan.blocked))
                        const Text('× marks a blocked seat.'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Applies to every departure using this vehicle.'),
                if (plan.count == 0) const Text('Add a seat to continue.'),
                if (problem != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      problem!,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: look.solid,
                    foregroundColor: look.onSolid,
                    minimumSize: const Size(48, 52),
                  ),
                  onPressed: reload
                      ? () => Navigator.pop(context)
                      : saving || plan.count == 0
                      ? null
                      : _review,
                  child: Text(
                    reload
                        ? 'Return to vehicle'
                        : saving
                        ? 'Saving…'
                        : 'Review layout',
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          );
        },
      ),
    );
  }
}
