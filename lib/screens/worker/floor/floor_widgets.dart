// lib/screens/worker/floor/floor_widgets.dart
// =============================================================================
// Pieces of the waiter's floor: the table mark, the status chips, the table
// card, and the sheets for seating guests, adding dishes and giving a table to
// another waiter. Two-tone like Home: the screens pass the panel colours (top
// and the action bar) or the lower colours (the floor itself).
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_item_sheet.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/floor_models.dart';
import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/widgets/shared_bill/shared_bill_sheets.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

/// The table's mark: a squircle with its short label.
class FloorTableMark extends StatelessWidget {
  const FloorTableMark({
    super.key,
    required this.label,
    required this.colors,
    this.size = 48,
    this.highlight,
  });

  final String label;
  final AzamanColors colors;
  final double size;
  final Color? highlight;

  @override
  Widget build(BuildContext context) {
    final fill = highlight ?? colors.textPrimary;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: fill,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(size * 0.62),
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          color: highlight == null ? colors.surface : Colors.white,
          fontSize: size * (label.length > 2 ? 0.30 : 0.36),
          fontWeight: FontWeight.w900,
          letterSpacing: -0.3,
        ),
      ),
    );
  }
}

Widget floorSheetTitle(AzamanColors c, String text, {String? sub}) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(
      text,
      style: TextStyle(
        color: c.textPrimary,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
    ),
    if (sub != null) ...[
      const SizedBox(height: 4),
      Text(sub, style: TextStyle(color: c.textSecondary, fontSize: 12.5)),
    ],
  ],
);

/// A time passing is never evidence that the kitchen has finished a dish.
String floorEstimateLabel(
  BuildContext context,
  DateTime readyBy,
  DateTime now,
) {
  final status = readyBy.isAfter(now) ? 'Estimated ready' : 'Estimate passed';
  return '$status · ${TimeOfDay.fromDateTime(readyBy.toLocal()).format(context)}';
}

/// An open table can outlast its estimate without another kitchen event.
/// Only the time label needs to rebuild, once, when the deadline passes.
class FloorEstimateText extends StatefulWidget {
  const FloorEstimateText({
    super.key,
    required this.readyBy,
    this.prefix,
    this.clock,
    this.style,
  });

  final DateTime readyBy;
  final String? prefix;
  final DateTime Function()? clock;
  final TextStyle? style;

  @override
  State<FloorEstimateText> createState() => _FloorEstimateTextState();
}

class _FloorEstimateTextState extends State<FloorEstimateText> {
  Timer? _deadline;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(FloorEstimateText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.readyBy != oldWidget.readyBy ||
        widget.clock != oldWidget.clock) {
      _schedule();
    }
  }

  void _schedule() {
    _deadline?.cancel();
    final remaining = widget.readyBy.difference(_now);
    if (remaining <= Duration.zero) return;
    // Timer truncates fractional milliseconds. Round up to avoid waking
    // while the estimate is still ahead of the clock.
    final millis = (remaining.inMicroseconds + 999) ~/ 1000;
    _deadline = Timer(Duration(milliseconds: millis), () => setState(() {}));
  }

  @override
  void dispose() {
    _deadline?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    [
      if (widget.prefix case final prefix?) prefix,
      floorEstimateLabel(context, widget.readyBy, _now),
    ].join(' · '),
    style: widget.style,
  );
}

Color floorToneColor(AzamanColors c, KitchenTone? tone) => switch (tone) {
  KitchenTone.waiting => c.warning,
  KitchenTone.active => c.accent,
  KitchenTone.ready => c.success,
  KitchenTone.done => c.textTertiary,
  KitchenTone.problem => c.danger,
  _ => c.textTertiary,
};

/// What a waiter calls a dish's place in the kitchen.
String floorStateLabel(KitchenState? s) => switch (s) {
  KitchenState.notSent => 'Not sent',
  KitchenState.awaitingConfirmation => 'To confirm',
  KitchenState.held => 'Kitchen on hold',
  KitchenState.sent => 'In the kitchen',
  KitchenState.preparing => 'Cooking',
  KitchenState.ready => 'Ready on the pass',
  KitchenState.served => 'Served',
  KitchenState.unavailable => 'Not available',
  null => 'Unknown',
};

class FloorChip extends StatelessWidget {
  const FloorChip({
    super.key,
    required this.text,
    required this.color,
    this.icon,
    required this.colors,
  });
  final String text;
  final Color color;
  final IconData? icon;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: colors.isDark ? 0.22 : 0.16),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 13,
              color: colors.isDark
                  ? color
                  : Color.alphaBlend(
                      colors.textPrimary.withValues(alpha: 0.35),
                      color,
                    ),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: colors.isDark
                  ? color
                  : Color.alphaBlend(
                      colors.textPrimary.withValues(alpha: 0.45),
                      color,
                    ),
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

String floorSince(DateTime? at, DateTime now) {
  if (at == null) return '';
  final m = now.difference(at).inMinutes;
  if (m < 1) return 'just seated';
  if (m < 60) return '$m min';
  final h = m ~/ 60;
  return '${h}h ${m % 60}m';
}

/// One table on the floor.
class FloorTableCard extends StatelessWidget {
  const FloorTableCard({
    super.key,
    required this.table,
    required this.colors,
    required this.now,
    required this.onOpen,
    this.onQuick,
    this.quickLabel,
    this.busy = false,
  });

  final FloorTable table;
  final AzamanColors colors;
  final DateTime now;
  final VoidCallback onOpen;
  final VoidCallback? onQuick;
  final String? quickLabel;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final guests = table.walkIn
        ? 'Walk-in'
        : table.guestCount <= 1
        ? (table.customerName ?? '1 guest')
        : '${table.guestCount} guests';
    final chips = <Widget>[
      if (table.readyItems.isNotEmpty)
        FloorChip(
          text: '${table.readyCount} ready',
          color: c.success,
          icon: HugeIconsStroke.dish01,
          colors: c,
        ),
      if (table.awaitingTickets > 0)
        FloorChip(
          text: '${table.awaitingDishCount} to confirm',
          color: c.warning,
          icon: HugeIconsStroke.timer02,
          colors: c,
        ),
      if (table.inKitchenTickets > 0)
        FloorChip(
          text: 'Cooking',
          color: c.accent,
          icon: HugeIconsStroke.chefHat,
          colors: c,
        ),
      if (table.billRequested)
        FloorChip(
          text: 'Asked for the bill',
          color: c.danger,
          icon: HugeIconsStroke.invoice01,
          colors: c,
        ),
      if (table.isFinalized && !table.billRequested)
        FloorChip(
          text: 'Bill sent',
          color: c.textSecondary,
          icon: HugeIconsStroke.invoice01,
          colors: c,
        ),
    ];
    return Material(
      color: c.card,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        key: ValueKey('floor-table-${table.tabId}'),
        borderRadius: BorderRadius.circular(22),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  FloorTableMark(
                    label: table.badge,
                    colors: c,
                    highlight: table.readyItems.isNotEmpty ? c.success : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          table.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            guests,
                            floorSince(table.openedAt, now),
                            if (!table.mine && table.waiter != null)
                              table.waiter!.name,
                          ].where((s) => s.isNotEmpty).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    table.totalGhs == null ? '—' : 'GH₵ ${table.totalGhs}',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              if (chips.isNotEmpty || onQuick != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(spacing: 6, runSpacing: 6, children: chips),
                    ),
                    if (onQuick != null && quickLabel != null)
                      FilledButton(
                        key: ValueKey('floor-quick-${table.tabId}'),
                        onPressed: busy ? null : onQuick,
                        style: FilledButton.styleFrom(
                          backgroundColor: c.textPrimary,
                          foregroundColor: c.surface,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          minimumSize: const Size(0, 40),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: busy
                            ? AzTurning(size: 16, color: c.surface)
                            : Text(
                                quickLabel!,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── Sheets ──────────────────────────────────────────────────────────────────

/// Seat guests: pick a free table, then a walk-in name or the guest's AZM-ID.
/// Answers the server's table, or null when the waiter closed the sheet.
Future<FloorTable?> showSeatGuestsSheet(
  BuildContext context,
  WidgetRef ref,
  List<FloorFreeTable> free,
) {
  final c = ref.read(themeProvider).colors;
  return showModalBottomSheet<FloorTable>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surface,
    builder: (_) => _SeatSheet(free: free),
  );
}

class _SeatSheet extends ConsumerStatefulWidget {
  const _SeatSheet({required this.free});
  final List<FloorFreeTable> free;
  @override
  ConsumerState<_SeatSheet> createState() => _SeatSheetState();
}

class _SeatSheetState extends ConsumerState<_SeatSheet> {
  String? _tableId;
  final _guest = TextEditingController();
  final _azm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _guest.dispose();
    _azm.dispose();
    super.dispose();
  }

  Future<void> _seat() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final table = await ref
          .read(floorServiceProvider)
          .seat(
            tableId: _tableId,
            guestLabel: _guest.text,
            customerAzamanId: _azm.text,
          );
      if (mounted) Navigator.of(context).pop(table);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = floorErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(themeProvider).colors;
    final canSeat =
        !_busy &&
        (_tableId != null ||
            _guest.text.trim().isNotEmpty ||
            _azm.text.trim().isNotEmpty);
    InputDecoration field(String hint, IconData icon) => InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, size: 18, color: c.textTertiary),
      filled: true,
      fillColor: c.softSurface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(99),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    );
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              floorSheetTitle(
                c,
                'Seat guests',
                sub: 'The table becomes yours.',
              ),
              const SizedBox(height: 14),
              if (widget.free.isEmpty)
                Text(
                  'Every table is taken. Seat a walk-in by name.',
                  style: TextStyle(color: c.textSecondary, fontSize: 13),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final t in widget.free)
                      GestureDetector(
                        key: ValueKey('seat-table-${t.id}'),
                        onTap: () => setState(
                          () => _tableId = _tableId == t.id ? null : t.id,
                        ),
                        child: Column(
                          children: [
                            FloorTableMark(
                              label: t.label.replaceAll(
                                RegExp(r'^table\s*', caseSensitive: false),
                                '',
                              ),
                              colors: c,
                              size: 54,
                              highlight: _tableId == t.id ? c.accent : null,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              t.seats == null ? ' ' : '${t.seats} seats',
                              style: TextStyle(
                                color: c.textTertiary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('seat-guest-name'),
                controller: _guest,
                onChanged: (_) => setState(() {}),
                textCapitalization: TextCapitalization.words,
                decoration: field(
                  'Guest name (walk-in)',
                  HugeIconsStroke.userAccount,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('seat-guest-azm'),
                controller: _azm,
                onChanged: (_) => setState(() {}),
                textCapitalization: TextCapitalization.characters,
                decoration: field(
                  'Or their AZM-ID, to bill their app',
                  HugeIconsStroke.qrCode,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    color: c.danger,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const ValueKey('seat-confirm'),
                  style: billPrimaryButton(context, c),
                  onPressed: canSeat ? _seat : null,
                  child: _busy
                      ? AzTurning(size: 18, color: c.onAccent)
                      : const Text('Seat them'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The menu on the waiter's phone: one tap adds a dish to the table. Each
/// add waits for the server; the sheet says "Added" only when it answered.
Future<FloorTable?> showAddDishesSheet(
  BuildContext context,
  WidgetRef ref,
  FloorTable table,
) {
  final c = ref.read(themeProvider).colors;
  final floor = ref.read(floorControllerProvider.notifier);
  return showModalBottomSheet<FloorTable>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surface,
    builder: (_) => _AddDishesSheet(table: table, floor: floor),
  );
}

class _AddDishesSheet extends ConsumerStatefulWidget {
  const _AddDishesSheet({required this.table, required this.floor});
  final FloorController floor;
  final FloorTable table;
  @override
  ConsumerState<_AddDishesSheet> createState() => _AddDishesSheetState();
}

class _AddDishesSheetState extends ConsumerState<_AddDishesSheet> {
  late Future<FloorMenu> _menu;
  bool _expired = false;

  bool get _canAdd {
    if (!mounted || _expired) return false;
    final snap = ref.read(floorControllerProvider).valueOrNull;
    final live = snap?.byTab(widget.table.tabId);
    return identical(
          widget.floor,
          ref.read(floorControllerProvider.notifier),
        ) &&
        live != null &&
        live.status == 'OPEN' &&
        live.locationId == widget.table.locationId &&
        live.waiter?.id == widget.table.waiter?.id &&
        (live.mine || live.nobodys || snap!.canAssign);
  }

  FloorTable? _latest;
  final Map<String, int> _added = {};
  final Set<String> _busy = {};
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _menu = ref
        .read(floorServiceProvider)
        .menu(locationId: widget.table.locationId);
  }

  /// A size, an extra or a word for the kitchen: the sheet a guest uses.
  Future<void> _choose(FloorDish dish) => AzamanSheet.showPanel<void>(
    context,
    builder: (_, scroll) => EatItemSheet(
      product: BusinessProduct.fromJson(dish.raw),
      dish: RestaurantDish.fromBusinessProductJson(dish.raw),
      icon: HugeIconsStroke.restaurant01,
      colors: ref.read(themeProvider).colors,
      scrollController: scroll,
      onAdd: (selection, quantity, note) =>
          _add(dish, quantity: quantity, selection: selection, note: note),
    ),
  );

  Future<void> _add(
    FloorDish dish, {
    int quantity = 1,
    Map<String, String> selection = const {},
    String? note,
  }) async {
    if (!_canAdd || _busy.contains(dish.id)) return;
    setState(() {
      _busy.add(dish.id);
      _error = null;
    });
    try {
      final t = await ref
          .read(floorServiceProvider)
          .addDish(
            widget.table.tabId,
            dish.id,
            quantity: quantity,
            selection: selection,
            note: note,
          );
      if (!_canAdd) return;
      setState(() {
        _latest = t;
        _added[dish.id] = (_added[dish.id] ?? 0) + quantity;
      });
    } catch (e) {
      if (mounted) setState(() => _error = floorErrorText(e));
    } finally {
      if (mounted) setState(() => _busy.remove(dish.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(themeProvider).colors;
    ref.listen(floorControllerProvider, (_, next) {
      if (!_expired && !_canAdd) setState(() => _expired = true);
    });
    if (!_canAdd) {
      return SafeArea(
        child: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Table access changed. Close menu.'),
        ),
      );
    }
    final total = _added.values.fold(0, (a, b) => a + b);
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.86,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            child: Row(
              children: [
                Expanded(
                  child: floorSheetTitle(
                    c,
                    'Add to ${widget.table.title}',
                    sub: 'Tap a dish to add one.',
                  ),
                ),
                TextButton(
                  key: const ValueKey('add-dishes-done'),
                  onPressed: () =>
                      Navigator.of(context).pop(_canAdd ? _latest : null),
                  child: Text(
                    total == 0 ? 'Close' : 'Done ($total)',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Find a dish',
                prefixIcon: Icon(
                  HugeIconsStroke.search01,
                  size: 18,
                  color: c.textTertiary,
                ),
                filled: true,
                fillColor: c.softSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(99),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Text(
                _error!,
                style: TextStyle(
                  color: c.danger,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Expanded(
            child: FutureBuilder<FloorMenu>(
              future: _menu,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const AzLoadingRows(rows: 3);
                }
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        floorErrorText(snap.error!),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.textSecondary),
                      ),
                    ),
                  );
                }
                final sections = snap.data!.sections
                    .map(
                      (s) => (
                        s,
                        s.dishes
                            .where(
                              (d) =>
                                  _query.isEmpty ||
                                  d.name.toLowerCase().contains(_query),
                            )
                            .toList(),
                      ),
                    )
                    .where((p) => p.$2.isNotEmpty)
                    .toList();
                if (sections.isEmpty) {
                  return Center(
                    child: Text(
                      'No dishes',
                      style: TextStyle(color: c.textSecondary),
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  children: [
                    for (final (section, dishes) in sections) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 6),
                        child: Text(
                          section.name.toUpperCase(),
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      for (final d in dishes) _dishRow(c, d),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _dishRow(AzamanColors c, FloorDish d) {
    final count = _added[d.id] ?? 0;
    final busy = _busy.contains(d.id);
    final why = d.soldOut
        ? 'Sold out'
        : d.priceGhs == null
        ? 'No cedi price'
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: c.softSurface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: ValueKey('add-dish-${d.id}'),
          borderRadius: BorderRadius.circular(16),
          onTap: !d.orderable || busy
              ? null
              : d.hasChoices
              ? () => _choose(d)
              : () => _add(d),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.name,
                        style: TextStyle(
                          color: d.orderable ? c.textPrimary : c.textTertiary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        why ??
                            '${d.hasChoices ? 'From ' : ''}GH₵ ${d.priceGhs}',
                        style: TextStyle(
                          color: why == null ? c.textSecondary : c.danger,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (count > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'Added ×$count',
                      style: TextStyle(
                        color: c.success,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                if (d.orderable && !d.hasChoices)
                  IconButton(
                    key: ValueKey('add-dish-note-${d.id}'),
                    tooltip: 'Add ${d.name} with a note',
                    onPressed: busy ? null : () => _choose(d),
                    icon: Icon(
                      HugeIconsStroke.pencilEdit01,
                      size: 20,
                      color: c.textSecondary,
                    ),
                  ),
                SizedBox(
                  width: 34,
                  height: 48,
                  child: busy
                      ? Padding(
                          padding: const EdgeInsets.all(8),
                          child: AzTurning(size: 28, color: c.accent),
                        )
                      : Icon(
                          HugeIconsStroke.addCircle,
                          color: d.orderable ? c.textPrimary : c.textTertiary,
                          size: 26,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Give a table to a waiter (restaurant.floor.assign). Answers the chosen
/// user id, or -1 for "nobody", or null when closed.
Future<int?> showAssignSheet(
  BuildContext context,
  WidgetRef ref,
  List<FloorWaiter> waiters, {
  required FloorTable table,
}) async {
  final current = table.waiter?.id;
  final floor = ref.read(floorControllerProvider.notifier);
  final c = ref.read(themeProvider).colors;
  bool matches(FloorTable? fresh) =>
      fresh != null &&
      fresh.status == 'OPEN' &&
      fresh.tableId == table.tableId &&
      fresh.locationId == table.locationId &&
      fresh.waiter?.id == current;
  final candidates = {
    for (final w in waiters)
      if (w.id > 0) w.id,
  };
  var expired = false;
  final chosen = await showModalBottomSheet<int>(
    context: context,
    backgroundColor: c.surface,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => Consumer(
      builder: (context, sheet, _) {
        final live = sheet.watch(floorControllerProvider).valueOrNull;
        final fresh = live?.byTab(table.tabId);
        if (expired ||
            !identical(floor, sheet.watch(floorControllerProvider.notifier)) ||
            live == null ||
            !live.canAssign ||
            fresh == null ||
            !matches(fresh)) {
          expired = true;
          return SafeArea(
            child: TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Table access changed. Close picker.'),
            ),
          );
        }
        // Only count tables on this floor. A person's presence in this list
        // means they can serve here, not that they are on shift.
        final loads = <int, int>{};
        for (final row in live.tables) {
          final id = row.waiter?.id;
          if (id == null || row.locationId != fresh.locationId) continue;
          loads[id] = (loads[id] ?? 0) + 1;
        }
        final eligible = {
          for (final w in live.waiters)
            if (candidates.contains(w.id)) w.id: w,
        }.values.toList();
        final attention = [
          if (fresh.readyCount > 0) '${fresh.readyCount} ready',
          if (fresh.awaitingTickets > 0) '${fresh.awaitingTickets} to confirm',
          if (fresh.billRequested) 'Bill requested',
        ];
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
            ),
            child: ListView.builder(
              key: const ValueKey('floor-assign-list'),
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              shrinkWrap: true,
              itemCount: eligible.length + 2,
              itemBuilder: (_, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: floorSheetTitle(
                      c,
                      'Assign ${fresh.title}',
                      sub: attention.isEmpty
                          ? 'Tables on this floor'
                          : attention.join(' · '),
                    ),
                  );
                }
                if (index == eligible.length + 1) {
                  return ListTile(
                    key: const ValueKey('assign-nobody'),
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      HugeIconsStroke.userRemove01,
                      color: c.textSecondary,
                    ),
                    title: Text(
                      current == null ? 'Unassigned' : 'Remove assignment',
                    ),
                    onTap: current == null
                        ? null
                        : () => Navigator.of(ctx).pop(-1),
                  );
                }
                final w = eligible[index - 1];
                final count = loads[w.id] ?? 0;
                final role = w.role?.trim();
                final name = w.name.trim();
                final selected = w.id == current;
                return ListTile(
                  key: ValueKey('assign-${w.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: FloorTableMark(
                    label: name.isEmpty
                        ? '—'
                        : name.characters.first.toUpperCase(),
                    colors: c,
                    size: 36,
                  ),
                  title: Text(
                    name.isEmpty ? '—' : name,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if (role != null && role.isNotEmpty) _roleLabel(role),
                      '$count ${count == 1 ? 'table' : 'tables'} here',
                      if (selected) 'Current',
                    ].join(' · '),
                    style: TextStyle(color: c.textSecondary, fontSize: 12),
                  ),
                  trailing: selected
                      ? Icon(HugeIconsStroke.tick02, color: c.success)
                      : null,
                  onTap: selected ? null : () => Navigator.of(ctx).pop(w.id),
                );
              },
            ),
          ),
        );
      },
    ),
  );
  if (expired || chosen == null || !context.mounted) return null;
  final live = ref.read(floorControllerProvider).valueOrNull;
  final fresh = live?.byTab(table.tabId);
  if (!identical(floor, ref.read(floorControllerProvider.notifier)) ||
      live == null ||
      !live.canAssign ||
      !matches(fresh) ||
      (chosen == -1
          ? current == null
          : chosen == current ||
                !candidates.contains(chosen) ||
                !live.waiters.any((w) => w.id == chosen))) {
    return null;
  }
  return chosen;
}

String _roleLabel(String role) => switch (role) {
  'OWNER' => 'Owner',
  'WAITER' => 'Waiter',
  'MANAGER' => 'Manager',
  'SUPERVISOR' => 'Supervisor',
  'CASHIER' => 'Cashier',
  _ => role[0] + role.substring(1).toLowerCase(),
};
