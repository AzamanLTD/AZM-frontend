// lib/work/eat/kitchen_sheets.dart
// =============================================================================
// THE KITCHEN'S SMALL SHEETS: one dish (ready, or none left), and how the
// kitchen takes orders (paused, and whether a waiter checks them first).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/work/eat/floor_sheets.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:azaman/work/work_ui.dart';

/// "GRILL" as a cook says it: "Grill".
String kitchenPlace(String station) => station.length < 2
    ? station
    : station[0].toUpperCase() +
          station.substring(1).toLowerCase().replaceAll('_', ' ');

class KitchenDishSheet extends StatefulWidget {
  const KitchenDishSheet({
    super.key,
    required this.ticket,
    required this.item,
    required this.tone,
    required this.onReady,
    required this.onOut,
  });
  final KitchenTicket ticket;
  final KitchenItem item;
  final WorkTone tone;
  final VoidCallback onReady;
  final VoidCallback onOut;

  @override
  State<KitchenDishSheet> createState() => _KitchenDishSheetState();
}

class _KitchenDishSheetState extends State<KitchenDishSheet> {
  bool _out = false;

  void _do(VoidCallback act) {
    Navigator.of(context).pop();
    act();
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    if (_out) {
      return FloorSheetFrame(
        children: [
          FloorSheetTitle(
            'No more ${i.name}?',
            under:
                'It leaves this ticket, and nobody can order it until you put '
                'it back on the menu.',
          ),
          const SizedBox(height: 16),
          WorkButton(
            key: const ValueKey('dish-out-confirm'),
            label: 'Yes, none left',
            kind: WorkButtonKind.danger,
            onTap: () => _do(widget.onOut),
          ),
          const SizedBox(height: 8),
          WorkButton(
            label: 'Go back',
            kind: WorkButtonKind.quiet,
            onTap: () => setState(() => _out = false),
          ),
        ],
      );
    }
    return FloorSheetFrame(
      children: [
        FloorSheetTitle(
          '${i.quantity}× ${i.name}',
          over: widget.ticket.title,
          under: i.note,
        ),
        const SizedBox(height: 16),
        WorkButton(
          key: const ValueKey('dish-ready'),
          label: 'This one is ready',
          tone: widget.tone,
          icon: HugeIconsStroke.tick02,
          onTap: () => _do(widget.onReady),
        ),
        const SizedBox(height: 10),
        WorkButton(
          key: const ValueKey('dish-out'),
          label: 'We have run out',
          kind: WorkButtonKind.dangerOutline,
          onTap: () => setState(() => _out = true),
        ),
      ],
    );
  }
}

class KitchenRulesSheet extends ConsumerStatefulWidget {
  const KitchenRulesSheet({
    super.key,
    required this.tone,
    required this.service,
    required this.stillAllowed,
    required this.canManage,
    required this.canSet,
  });
  final WorkTone tone;
  final KitchenService service;
  final bool Function() stillAllowed;
  final bool canManage;
  final bool canSet;

  @override
  ConsumerState<KitchenRulesSheet> createState() => _KitchenRulesSheetState();
}

class _KitchenRulesSheetState extends ConsumerState<KitchenRulesSheet> {
  bool _busy = false;
  String? _problem;

  bool _current() =>
      mounted &&
      identical(widget.service, ref.read(kitchenServiceProvider)) &&
      widget.stillAllowed();

  Future<void> _do(Future<void> Function(KitchenService) call) async {
    if (_busy) return;
    if (!_current()) {
      setState(() => _problem = 'Access changed. Reopen the kitchen.');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await call(widget.service);
      if (!_current()) return;
      ref.invalidate(kitchenRulesProvider);
      await ref.read(kitchenRulesProvider.future);
      if (_current()) await ref.read(kitchenBoardProvider.notifier).refresh();
    } catch (e) {
      AzamanHaptics.warn();
      if (mounted) _problem = kitchenErrorText(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    if (!identical(widget.service, ref.watch(kitchenServiceProvider)) ||
        !widget.stillAllowed()) {
      return const FloorSheetFrame(
        children: [FloorSheetTitle('Access changed. Reopen the kitchen.')],
      );
    }
    // Keeps the board under this sheet read.
    ref.watch(kitchenBoardProvider.select((b) => b.readAt));
    final rules = ref.watch(kitchenRulesProvider).asData?.value;
    if (rules == null) {
      return const FloorSheetFrame(
        children: [FloorSheetTitle('The kitchen could not be read')],
      );
    }
    final n = rules.waiting;
    return FloorSheetFrame(
      children: [
        FloorSheetTitle(
          rules.paused ? 'The kitchen is paused' : 'The kitchen is open',
          under: !rules.paused
              ? 'Pause it in a rush. New orders wait, nothing is lost.'
              : n == 0
              ? 'New orders wait until you start again.'
              : '$n order${n == 1 ? '' : 's'} will come in when you start again.',
        ),
        if (widget.canManage) ...[
          const SizedBox(height: 16),
          WorkButton(
            key: const ValueKey('kitchen-pause'),
            label: rules.paused ? 'Start again' : 'Pause the kitchen',
            tone: widget.tone,
            icon: rules.paused ? HugeIconsStroke.fire : HugeIconsStroke.pause,
            onTap: _busy
                ? null
                : () => _do(
                    (s) => s.pause(
                      !rules.paused,
                      everywhere: rules.paused && rules.everywhere,
                    ),
                  ),
          ),
        ],
        if (widget.canSet) ...[
          const SizedBox(height: 14),
          SwitchListTile.adaptive(
            key: const ValueKey('kitchen-waiter-checks'),
            contentPadding: EdgeInsets.zero,
            activeTrackColor: widget.tone.seed,
            title: Text(
              "A waiter checks guests' orders first",
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15.5,
              ),
            ),
            subtitle: Text(
              rules.waiterChecks
                  ? 'What a guest orders at the table waits for the waiter.'
                  : 'What a guest orders at the table goes straight to the kitchen.',
              style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
            ),
            value: rules.waiterChecks,
            onChanged: _busy ? null : (v) => _do((s) => s.waiterChecks(v)),
          ),
        ],
        if (_problem != null) ...[
          const SizedBox(height: 10),
          WorkNote(
            key: const ValueKey('kitchen-rules-problem'),
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: _problem!,
          ),
        ],
      ],
    );
  }
}
