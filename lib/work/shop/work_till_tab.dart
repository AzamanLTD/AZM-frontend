// lib/work/shop/work_till_tab.dart
// =============================================================================
// TILL (Work mode, Shop): the phone as the till. Approved mock: 02-shop.png,
// screens 1 and 2.
//
// Benchmarks: Shopify POS (tile grid, persistent basket, one big Charge
// button), Square POS (search plus scan, tender screen) and local wallet apps
// (the wait state of a Mobile Money prompt).
//
// Money rules: cedis only, no USDC. A sale is "Paid" only after the server
// says so. A cash sale is recorded, never moved by Azaman. A payment prompt
// shows as waiting, in amber, until the customer approves it.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart'
    show shopBranchesProvider;
import 'package:azaman/marketplace/shop/shop_order_parts.dart' show ShopBranch;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart' show staffAccessProvider;
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/work/shop/customer_phone.dart';
import 'package:azaman/work/shop/good_choice.dart';
import 'package:azaman/work/shop/live_basket.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/shop/till_sales.dart';
import 'package:azaman/work/shop/stock_transfer_data.dart'
    show transferSerialLines;
import 'package:azaman/work/shop/till_serial_field.dart';
import 'package:azaman/work/shop/till_scan_page.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';

final workShelfProvider = FutureProvider.autoDispose
    .family<List<TillProduct>, ({String bizId, String? workplaceId})>((
      ref,
      store,
    ) async {
      final till = ref.watch(tillServiceProvider(store.workplaceId));
      final branch = await ref.watch(
        tillBranchProvider(store.workplaceId).future,
      );
      return till.shelf(branchId: branch);
    });

class WorkTillTab extends ConsumerStatefulWidget {
  const WorkTillTab({
    super.key,
    required this.tone,
    required this.bizId,
    this.workplaceId,
    this.demo = false,
    this.scanner,
    this.takeaway = false,
    this.poll = const Duration(seconds: 2),
  });

  final bool demo;
  final bool takeaway;
  final WorkTone tone;

  /// The store's public id (BIZ-…), for the shelf read.
  final String bizId;

  /// The same store's BusinessProfile.id, for the lookups and the sale.
  final String? workplaceId;

  /// Replaces the camera page (tests): returns the code read.
  final Future<String?> Function(BuildContext context)? scanner;
  final Duration poll;

  @override
  ConsumerState<WorkTillTab> createState() => _WorkTillTabState();
}

class _WorkTillTabState extends ConsumerState<WorkTillTab> {
  final _search = TextEditingController();
  static const _batch = 24;
  int _visible = _batch;
  String _lastSearch = '';

  @override
  void initState() {
    super.initState();
    // Also reset after a scan clears the controller programmatically.
    _search.addListener(() {
      if (_lastSearch != _search.text) {
        _lastSearch = _search.text;
        _visible = _batch;
      }
    });
  }

  String? _note;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _say(String? text) {
    if (mounted) setState(() => _note = text);
  }

  Future<void> _add(TillProduct p, {bool Function()? stillCurrent}) async {
    var choices = const <String, Object>{};
    // A product that cannot be sold says why before anything is asked.
    if (p.sellable && p.hasChoices) {
      final store = widget.workplaceId;
      final reviewed = ref.read(tillCartProvider(store));
      final chosen = await chooseOptions(context, p);
      if (!mounted ||
          widget.workplaceId != store ||
          !identical(reviewed, ref.read(tillCartProvider(store)))) {
        return;
      }
      if (chosen == null || stillCurrent?.call() == false) return;
      choices = chosen;
    }
    final ok = ref
        .read(tillCartProvider(widget.workplaceId).notifier)
        .add(p, choices);
    if (ok) {
      HapticFeedback.selectionClick();
      _say(null);
    } else if (p.soldOut) {
      _say('${p.name} is sold out.');
    } else if (p.needsSerialReview) {
      _say('Serial sales are unavailable. Check this item with the manager.');
    } else if (p.pesewas == null) {
      _say('${p.name} has no cedi price yet, so it cannot be sold here.');
    } else {
      _say('That is all the shelf has of ${p.name}.');
    }
  }

  /// A barcode or SKU: ask the server which product it is, then find it on
  /// the shelf. Words filter the tiles instead.
  Future<void> _lookup(
    String code,
    List<TillProduct> shelf, {
    bool typed = true,
  }) async {
    final text = code.trim();
    if (text.isEmpty) return;
    // The customer held out their phone, not a product.
    if (_phone case final phone? when isCustomerCode(text)) {
      return _connect(phone, text);
    }
    final exact = typed && text.toLowerCase().startsWith('sku:');
    final query = exact ? text.substring(4).trim() : text;
    if (query.isEmpty ||
        (!exact &&
            (!RegExp(r'^[0-9A-Za-z-]{5,}$').hasMatch(text) ||
                RegExp(r'^[A-Za-z]+$').hasMatch(text)))) {
      return;
    }
    final store = widget.workplaceId;
    final branch = ref.read(tillBranchProvider(store));
    final account = widget.demo ? null : ref.read(authProvider).user?.id;
    final key = (bizId: widget.bizId, workplaceId: store);
    bool current() =>
        mounted &&
        widget.workplaceId == store &&
        widget.bizId == key.bizId &&
        (widget.demo || ref.read(authProvider).user?.id == account) &&
        identical(ref.read(tillBranchProvider(store)), branch) &&
        identical(ref.read(workShelfProvider(key)).asData?.value, shelf);
    if (!current() || branch.isLoading || branch.hasError) return;
    try {
      final found = await ref
          .read(tillServiceProvider(store))
          .lookup(query, locationId: branch.asData?.value, exactSku: exact);
      if (!current()) return;
      if (found == null) {
        _say('No product in this store has the code $text.');
        return;
      }
      final p = shelf.where((p) => p.id == found.id).firstOrNull;
      if (p == null) {
        _say(
          '${found.name} is not on the shelf list, so it cannot be sold here.',
        );
        return;
      }
      _search.clear();
      setState(() {});
      await _add(p, stillCurrent: current);
    } catch (e) {
      if (current()) _say(tillErrorText(e));
    }
  }

  Future<void> _scan(List<TillProduct> shelf) async {
    final phone = _phone;
    final code =
        await (widget.scanner?.call(context) ??
            scanAtTill(context, title: 'Scan a barcode'));
    if (code == null || !mounted) return;
    if (isCustomerCode(code) && !identical(phone, _phone)) return;
    await _lookup(code, shelf, typed: false);
  }

  /// The customer's phone, in a real shop.
  CustomerPhone? get _phone => widget.workplaceId == null || widget.demo
      ? null
      : ref.read(customerPhoneProvider(widget.workplaceId).notifier);

  Future<void> _connect(CustomerPhone phone, String code) async {
    try {
      await phone.connect(
        code,
        branchId: ref.read(tillBranchProvider(widget.workplaceId)).valueOrNull,
        current: () => mounted && identical(_phone, phone),
      );
      if (!mounted) return;
      _search.clear();
      HapticFeedback.mediumImpact();
      _say(null);
    } catch (e) {
      _say(tillErrorText(e));
    }
  }

  /// Another branch keeps another shelf: the basket starts again.
  Future<void> _sellAt(ShopBranch? b) async {
    _phone?.letGo();
    ref.read(tillCartProvider(widget.workplaceId).notifier).clear();
    await rememberTillBranch(
      widget.workplaceId,
      b?.id,
      operatorId: ref.read(authProvider).user?.id,
    );
    if (mounted) ref.invalidate(tillBranchProvider(widget.workplaceId));
  }

  Future<void> _write(TillLine line) async {
    final store = widget.workplaceId;
    final reviewed = ref.read(tillCartProvider(store));
    final note = await askLineNote(context, line);
    if (note != null &&
        mounted &&
        widget.workplaceId == store &&
        identical(reviewed, ref.read(tillCartProvider(store)))) {
      ref.read(tillCartProvider(widget.workplaceId).notifier).write(line, note);
    }
  }

  /// Whether this person may give the money of a sale back.
  bool get _mayUndo {
    final access = ref.read(staffAccessProvider).valueOrNull;
    return access != null &&
        access.business.id == widget.workplaceId &&
        access.can('orders.refund');
  }

  Future<void> _charge() async {
    final store = widget.workplaceId;
    final cart = ref.read(tillCartProvider(store));
    if (cart.isEmpty) return;
    final service = ref.read(tillServiceProvider(store));
    final branch = ref.read(tillBranchProvider(store)).asData?.value;
    final phone = _phone;
    final nearbyBranch = phone?.presenceBranch;
    final tracked = cart.lines.any((line) => line.product.serialRequired);
    final accessAtReview = tracked && store != null && !widget.demo
        ? ref.read(tillAccessProvider(store)).asData?.value
        : null;
    final soleOutlet =
        accessAtReview != null &&
            !accessAtReview.mustChoose &&
            accessAtReview.branches.length == 1
        ? accessAtReview.branches.single.id
        : null;
    final saleBranch = branch ?? nearbyBranch ?? soleOutlet;
    final basketId = phone?.idForSale;
    final account = ref.read(authProvider).user?.id;
    final authorised = ref.read(staffAccessProvider).asData?.value;
    // The modal can outlive the station or the entire Work tab.
    bool stillCurrent() {
      if (!mounted || widget.workplaceId != store) return false;
      if (widget.demo || store == null) return true;
      if (ref.read(authProvider).user?.id != account) return false;
      final access = ref.read(staffAccessProvider).asData?.value;
      if (authorised != null || access != null) {
        if (access == null ||
            access.business.id != store ||
            !access.canUseTill) {
          return false;
        }
      }
      final saved = ref.read(tillBranchProvider(store));
      final available = ref.read(tillAccessProvider(store));
      if (saved.isLoading || saved.hasError || saved.asData?.value != branch) {
        return false;
      }
      if (available.isLoading || available.hasError || !available.hasValue) {
        return false;
      }
      final scope = available.requireValue;
      final branches = scope.branches;
      if (branch == null
          ? scope.mustChoose || branches.length > 1
          : !branches.any((b) => b.id == branch)) {
        return false;
      }
      if (!identical(phone, _phone)) return false;
      if (tracked && !branches.any((b) => b.id == saleBranch)) {
        return false;
      }
      if (nearbyBranch != null && !branches.any((b) => b.id == nearbyBranch)) {
        return false;
      }
      return ref.read(tillCartProvider(store)).saleKey == cart.saleKey;
    }

    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TenderSheet(
        demo: widget.demo,
        tone: widget.tone,
        service: service,
        cart: cart,
        poll: widget.poll,
        branchId: saleBranch,
        stillCurrent: stillCurrent,
        mayUndo: _mayUndo,
        phone: phone,
        basketId: basketId,
      ),
    );
    if (done == true &&
        mounted &&
        widget.workplaceId == store &&
        ref.read(tillCartProvider(store)).saleKey == cart.saleKey) {
      ref.read(tillCartProvider(store).notifier).clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final store = widget.workplaceId;
    final cart = ref.watch(tillCartProvider(store));
    final live = store != null && !widget.demo;
    final options = live ? ref.watch(tillAccessProvider(store)) : null;
    final saved = ref.watch(tillBranchProvider(store));
    final scope = options?.asData?.value;
    final branches = scope?.branches ?? const <ShopBranch>[];
    final at = saved.asData?.value;
    final here = branches.where((b) => b.id == at).firstOrNull;
    if (live && (saved.isLoading || options!.isLoading)) {
      return const AzLoadingRows();
    }
    if (live && (saved.hasError || options!.hasError)) {
      return TextButton(
        onPressed: () {
          ref.invalidate(tillBranchProvider(store));
          ref.invalidate(shopBranchesProvider(store));
          ref.invalidate(tillDoorProvider(store));
          ref.invalidate(tillAccessProvider(store));
        },
        child: const Text('Could not check branches. Try again'),
      );
    }
    if (live && scope?.mustChoose == true && branches.isEmpty) {
      return TextButton(
        onPressed: () => ref.invalidate(tillDoorProvider(store)),
        child: const Text('No branch assigned to this till. Check again'),
      );
    }
    if (live && at != null && branches.isEmpty) {
      return TextButton(
        onPressed: () => _sellAt(null),
        child: const Text('This branch is unavailable. Reset the basket'),
      );
    }
    if (live &&
        (scope?.mustChoose == true || branches.length > 1 || at != null) &&
        here == null) {
      return _WhichBranch(branches: branches, onChoose: _sellAt);
    }
    final shelf = ref.watch(
      workShelfProvider((bizId: widget.bizId, workplaceId: widget.workplaceId)),
    );
    // Said before anything is rung up, not after.
    final door = store == null || widget.demo
        ? null
        : ref.watch(tillDoorProvider(store)).valueOrNull;
    final words = _search.text.trim().toLowerCase();
    // Large text needs a wider and a taller tile.
    final large = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(10) / 10,
    );

    final tiles = shelf.valueOrNull ?? const <TillProduct>[];
    final shown = words.isEmpty
        ? tiles
        : [
            for (final p in tiles)
              if (p.name.toLowerCase().contains(words)) p,
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (door != null && (door.testing || !door.available)) ...[
          WorkNote(
            key: ValueKey(door.testing ? 'till-testing' : 'till-closed'),
            kind: WorkNoteKind.info,
            icon: door.testing ? HugeIconsStroke.labs : HugeIconsStroke.store01,
            text: door.testing
                ? 'Testing. What is sold here is marked as a test.'
                : 'This till does not take sales yet. You can look up prices '
                      'and stock.',
          ),
          const SizedBox(height: 10),
        ],
        if (here != null && (scope?.mustChoose == true || branches.length > 1))
          TillRow(
            key: const ValueKey('till-branch'),
            icon: HugeIconsStroke.store01,
            words: 'Selling at ${here.label}',
            act: 'Change',
            onTap: () => _sellAt(null),
          ),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 52,
                padding: const EdgeInsets.only(left: 14),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      HugeIconsStroke.search01,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('till-search'),
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                        ),
                        decoration: InputDecoration(
                          hintText: widget.takeaway
                              ? 'Search the menu'
                              : 'Search or type a barcode',
                          hintStyle: TextStyle(color: colors.textSecondary),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        onSubmitted: widget.takeaway
                            ? null
                            : (v) => _lookup(v, tiles),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!widget.takeaway) const SizedBox(width: 10),
            // Icon-only, so it carries its own spoken name and a tooltip.
            if (!widget.takeaway)
              Semantics(
                button: true,
                label: 'Scan a barcode',
                excludeSemantics: true,
                onTap: () => _scan(tiles),
                child: Tooltip(
                  message: 'Scan a barcode',
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Material(
                      color: widget.tone.seed,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        key: const ValueKey('till-scan'),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _scan(tiles),
                        child: const Icon(
                          HugeIconsStroke.qrCode,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (_note != null) ...[
          const SizedBox(height: 10),
          WorkNote(
            key: const ValueKey('till-note'),
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: _note!,
          ),
        ],
        const SizedBox(height: 14),
        if (shelf.isLoading && !shelf.hasValue)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: AzLoadingRows(rows: 3),
          )
        else if (shelf.hasError && !shelf.hasValue)
          const WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.wifiDisconnected01,
            text: 'The shelf could not be read. Pull down to try again.',
          )
        else if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                widget.takeaway
                    ? (words.isEmpty
                          ? 'No dishes on the menu yet'
                          : 'No matching dishes')
                    : words.isEmpty
                    ? 'No products on the shelf yet'
                    : 'No product matches “$words”',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          )
        else
          GridView(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: large > 1.25 ? 2 : 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 66 + 56 * large,
            ),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final p in shown.take(_visible))
                _Tile(
                  key: ValueKey('till-tile-${p.id}'),
                  product: p,
                  onTap: () => _add(p),
                ),
            ],
          ),
        const SizedBox(height: 16),
        if (shown.length > _visible)
          Center(
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => setState(() => _visible += _batch),
              child: Text('Show more ($_visible of ${shown.length})'),
            ),
          ),
        if (!widget.demo && store != null && door?.available != false) ...[
          CustomerPhoneRow(
            workplaceId: store,
            branchId: at,
            scanner: widget.scanner,
          ),
          const SizedBox(height: 6),
        ],
        _Basket(
          cart: cart,
          onChange: ref
              .read(tillCartProvider(widget.workplaceId).notifier)
              .change,
          onNote: _write,
          tone: widget.tone,
          onCharge: _charge,
        ),
        if (!widget.demo && store != null) ...[
          const SizedBox(height: 6),
          TillRow(
            key: const ValueKey('till-sales'),
            icon: HugeIconsStroke.invoice01,
            words: 'Earlier sales',
            onTap: () => pushWithHorizontalTransition<void>(
              context,
              TillSalesPage(workplaceId: store),
            ),
          ),
        ],
      ],
    );
  }
}

/// Asked once on this phone: every branch keeps its own shelf.
class _WhichBranch extends ConsumerWidget {
  const _WhichBranch({required this.branches, required this.onChoose});
  final List<ShopBranch> branches;
  final ValueChanged<ShopBranch> onChoose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Which branch do you sell at?',
          key: const ValueKey('till-which-branch'),
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        for (final b in branches)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: colors.surface,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(32),
                side: BorderSide(color: colors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('till-branch-${b.id}'),
                onTap: () => onChoose(b),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.label,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (b.address != null)
                        Text(
                          b.address!,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13.5,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile({super.key, required this.product, required this.onTap});
  final TillProduct product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final p = product;
    // One spoken phrase per tile: the name, then the price or why it cannot
    // be sold. A tap on an unsellable tile still explains itself, so it stays
    // a button.
    final status = p.soldOut
        ? 'sold out'
        : p.needsSerialReview
        ? 'serial sales unavailable'
        : p.pesewas == null
        ? 'no cedi price yet'
        : ghsText(p.pesewas);
    return Semantics(
      button: true,
      label: '${p.name}, $status',
      hint: !p.sellable
          ? null
          : p.hasChoices
          ? 'Asks which one'
          : 'Adds one to the basket',
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: p.sellable ? 1 : 0.5,
        child: Material(
          color: colors.surface,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: colors.border),
          ),
          child: InkWell(
            customBorder: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (p.picture == null)
                    Icon(
                      HugeIconsStroke.shoppingBag01,
                      size: 22,
                      color: colors.textSecondary,
                    )
                  else
                    Flexible(
                      child: ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(12),
                        child: AzamanNetworkImage(
                          imageUrl: p.picture,
                          width: 40,
                          height: 40,
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    p.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    p.soldOut
                        ? 'Sold out'
                        : p.needsSerialReview
                        ? 'Unavailable'
                        : ghsText(p.pesewas),
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Basket extends ConsumerWidget {
  const _Basket({
    required this.cart,
    required this.onChange,
    required this.onNote,
    required this.tone,
    required this.onCharge,
  });
  final TillCartState cart;
  final void Function(TillLine line, int by) onChange;
  final ValueChanged<TillLine> onNote;
  final WorkTone tone;
  final VoidCallback onCharge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;

    // Quantity steppers: 48 point targets (the Work-mode minimum) and a
    // spoken name that says which product they change.
    Widget step(IconData icon, String key, String label, VoidCallback f) =>
        Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: f,
          child: Tooltip(
            message: label,
            child: SizedBox(
              width: kMinInteractiveDimension,
              height: kMinInteractiveDimension,
              child: InkWell(
                key: ValueKey(key),
                borderRadius: BorderRadius.circular(12),
                onTap: f,
                child: Icon(icon, size: 18, color: colors.textPrimary),
              ),
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      cart.isEmpty
                          ? 'Basket is empty'
                          : 'Basket · ${cart.count} item${cart.count == 1 ? '' : 's'}',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (!cart.isEmpty)
                    Flexible(
                      child: Text(
                        ghsText(cart.pesewas),
                        key: const ValueKey('till-total'),
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                ],
              ),
              for (final l in cart.lines) ...[
                const SizedBox(height: 6),
                Row(
                  key: ValueKey('till-line-${l.id}'),
                  children: [
                    Expanded(
                      child: MergeSemantics(
                        child: Semantics(
                          button: true,
                          hint: 'Writes a note on it',
                          child: InkWell(
                            key: ValueKey('till-note-${l.id}'),
                            onTap: () => onNote(l),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${l.product.name} ×${l.qty}',
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    [
                                      ghsText(l.pesewas),
                                      ?l.words,
                                      l.note ?? 'Add a note',
                                    ].join(' · '),
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    step(
                      HugeIconsStroke.minusSign,
                      'till-minus-${l.id}',
                      'Remove one ${l.product.name}',
                      () => onChange(l, -1),
                    ),
                    step(
                      HugeIconsStroke.plusSign,
                      'till-plus-${l.id}',
                      'Add one ${l.product.name}',
                      () => onChange(l, 1),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        WorkButton(
          key: const ValueKey('till-charge'),
          label: cart.isEmpty ? 'Charge' : 'Review payment',
          tone: tone,
          onTap: cart.isEmpty ? null : onCharge,
        ),
      ],
    );
  }
}

// ── Charge ──────────────────────────────────────────────────────────────────

enum _Stage { choose, cash, phone, waiting, receipt }

class _TenderSheet extends ConsumerStatefulWidget {
  final bool demo;
  const _TenderSheet({
    required this.demo,
    required this.tone,
    required this.service,
    required this.cart,
    required this.poll,
    required this.branchId,
    required this.stillCurrent,
    required this.basketId,
    required this.mayUndo,
    required this.phone,
  });

  /// Kept while this is open: whoever is on the basket gets the receipt.
  final CustomerPhone? phone;
  final String? branchId;
  final bool Function() stillCurrent;
  final String? basketId;
  final bool mayUndo;
  final WorkTone tone;

  /// The till of the store the basket was filled at, kept while this is open.
  final TillService service;
  final TillCartState cart;
  final Duration poll;

  @override
  ConsumerState<_TenderSheet> createState() => _TenderSheetState();
}

class _TenderSheetState extends ConsumerState<_TenderSheet> {
  Future<TillTerms> _reviewTerms() => widget.service.cashTerms(
    widget.cart.pesewas,
    includeBranches: widget.service.workplaceId != null && !widget.demo,
  );
  late Future<TillTerms> _cashAvailable = _reviewTerms();
  _Stage _stage = _Stage.choose;
  final _given = TextEditingController();
  final _phone = TextEditingController();
  bool _busy = false;
  String? _problem;
  PaymentIntent? _intent;
  TillReceipt? _receipt;
  String? _customer;
  Timer? _timer;

  late final String _saleKey = widget.cart.saleKey;

  // Staff-only and tied to this exact, immutable basket review. These
  // controllers must never be part of a basket push to a customer's phone.
  late final _serials = <int, TextEditingController>{
    for (final (i, line) in widget.cart.lines.indexed)
      if (line.product.serialRequired) i: TextEditingController(),
  };
  Map<int, List<String>> get _byLine => {
    for (final entry in _serials.entries)
      entry.key: transferSerialLines(entry.value.text),
  };
  bool _recoveringSerialSale = false;
  int? _tax;
  int get _total =>
      _receipt?.pesewas ??
      (widget.cart.pesewas + (_stage == _Stage.cash ? _tax ?? 0 : 0));

  @override
  void dispose() {
    _timer?.cancel();
    for (final field in _serials.values) {
      field.dispose();
    }
    _given.dispose();
    _phone.dispose();
    super.dispose();
  }

  int? get _givenPesewas {
    final t = _given.text.trim();
    if (t.isEmpty) return null;
    final match = RegExp(r'^(\d{1,12})(?:\.(\d{0,2}))?$').firstMatch(t);
    return match == null
        ? null
        : int.parse(match[1]! + (match[2] ?? '').padRight(2, '0'));
  }

  bool _canSubmit() {
    if (widget.stillCurrent() && widget.phone?.idForSale == widget.basketId) {
      return true;
    }
    setState(
      () => _problem =
          'The till changed. Close this sheet and check the branch and basket.',
    );
    return false;
  }

  Future<void> _cash() async {
    if (_busy || !_canSubmit()) return;
    final byLine = _byLine;
    final error = tillSerialError(widget.cart.lines, byLine);
    if (error != null) {
      setState(() => _problem = error);
      return;
    }
    final given = _givenPesewas;
    if (given == null) {
      setState(
        () => _problem = 'Enter cash in cedis with up to two decimal places.',
      );
      return;
    }
    if (given < _total) {
      setState(() => _problem = 'The cash given is less than the total.');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      // Same sale, same key: a retry never records the sale twice.
      final r = await widget.service.cash(
        lines: widget.cart.lines,
        given: given,
        key: '$_saleKey-cash',
        branchId: widget.branchId,
        liveBasketId: widget.basketId,
        serialsByLine: byLine,
      );
      if (!mounted) return;
      final phone = widget.phone;
      final expected = widget.basketId;
      for (final field in _serials.values) {
        field.clear();
      }
      // The server can retire this exact basket via socket before HTTP
      // returns. A different connection must never receive this receipt.
      if (!widget.stillCurrent() ||
          (phone?.idForSale != expected &&
              !(expected != null && phone?.completed(expected) == true))) {
        setState(
          () => _problem =
              'The till changed. Check the original sale before taking cash again.',
        );
        return;
      }
      HapticFeedback.mediumImpact();
      final watching = phone?.customerName;
      if (expected != null && phone?.idForSale == expected) phone?.sold();
      if (mounted) {
        setState(() {
          _customer = watching;
          _receipt = r;
          _stage = _Stage.receipt;
        });
      }
    } catch (e) {
      if (mounted) {
        final refused =
            e is ApiException &&
            e.statusCode >= 400 &&
            e.statusCode < 500 &&
            e.statusCode != 408;
        setState(() {
          if (_serials.isNotEmpty && !refused) _recoveringSerialSale = true;
          _problem = !refused || _recoveringSerialSale
              ? 'Sale not confirmed. Check the sales record before taking cash again. Retry this basket to recover the receipt.'
              : _serials.isNotEmpty
              ? 'Check the branch and serial numbers against the items before trying again.'
              : tillErrorText(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo(TillReceipt r) async {
    final paid = r.pesewas;
    final undone = await pushWithHorizontalTransition<bool>(
      context,
      UndoSaleSteps(
        workplaceId: widget.service.workplaceId,
        sale: TillSale(
          id: r.orderId!,
          serialUnitCount: r.serialUnitCount,
          words: [
            for (final l in r.lines)
              l.qty == 1 ? l.product.name : '${l.qty} × ${l.product.name}',
          ].join(', '),
          amountGhs: paid == null
              ? null
              : '${paid ~/ 100}.${(paid % 100).toString().padLeft(2, '0')}',
        ),
      ),
    );
    if (undone == true && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _start(String method) async {
    if (!_canSubmit()) return;
    String? phone;
    if (method == 'MOMO') {
      phone = _phone.text.replaceAll(RegExp(r'\s'), '');
      if (!RegExp(r'^0\d{9}$').hasMatch(phone)) {
        setState(
          () =>
              _problem = 'Enter the customer’s ten-digit Mobile Money number.',
        );
        return;
      }
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final i = await widget.service.startIntent(
        lines: widget.cart.lines,
        method: method,
        phone: phone,
        key: '$_saleKey-${method.toLowerCase()}',
      );
      if (!mounted) return;
      setState(() {
        _intent = i;
        _stage = _Stage.waiting;
      });
      _timer?.cancel();
      _timer = Timer.periodic(widget.poll, (_) => _poll());
    } catch (e) {
      if (mounted) setState(() => _problem = tillErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _poll() async {
    final i = _intent;
    if (i == null || !i.waiting) return;
    try {
      final next = await widget.service.intent(i.id);
      if (!mounted) return;
      if (next.paid) {
        _timer?.cancel();
        HapticFeedback.mediumImpact();
        setState(() {
          _intent = next;
          _receipt = TillReceipt(
            orderRef: next.orderRef ?? '—',
            pesewas: next.pesewas,
            method: next.method,
            lines: widget.cart.lines,
          );
          _stage = _Stage.receipt;
        });
      } else if (next.status == 'CANCELLED') {
        _timer?.cancel();
        setState(() {
          _intent = null;
          _stage = _Stage.choose;
          _problem = 'That payment was cancelled. Nothing was charged.';
        });
      }
    } catch (_) {
      // Keep waiting: a missed read is not a payment.
    }
  }

  Future<void> _cancel() async {
    final i = _intent;
    if (i == null) return;
    setState(() => _busy = true);
    try {
      await widget.service.cancelIntent(i.id);
      _timer?.cancel();
      if (mounted) {
        setState(() {
          _intent = null;
          _stage = _Stage.choose;
          _problem = 'Prompt cancelled. Nothing was charged.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _problem = tillErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    if (!_canSubmit()) return;
    final i = _intent;
    if (i == null) return;
    try {
      await widget.service.resendIntent(i.id);
      if (mounted) setState(() => _problem = 'Prompt sent again.');
    } catch (e) {
      if (mounted) setState(() => _problem = tillErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final tone = widget.tone;
    final receipt = _stage == _Stage.receipt;

    Widget method(String key, IconData icon, String label, VoidCallback f) =>
        Expanded(
          child: Material(
            color: colors.surface,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: colors.border),
            ),
            child: InkWell(
              key: ValueKey(key),
              customBorder: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              onTap: _busy ? null : f,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  children: [
                    Icon(icon, size: 24, color: tone.seed),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    Widget body;
    switch (_stage) {
      case _Stage.choose:
        if (!widget.demo) {
          body = FutureBuilder<TillTerms>(
            future: _cashAvailable,
            builder: (context, state) {
              if (state.connectionState != ConnectionState.done) {
                return const Text('Checking this till...');
              }
              final scope = state.data?.scope;
              if (scope != null &&
                  (widget.branchId == null
                      ? scope.mustChoose || scope.branches.length > 1
                      : !scope.branches.any((b) => b.id == widget.branchId))) {
                return TextButton(
                  onPressed: () {
                    ref.invalidate(
                      tillDoorProvider(widget.service.workplaceId),
                    );
                    Navigator.of(context).pop(false);
                  },
                  child: const Text(
                    'Till access changed. Check branches again',
                  ),
                );
              }
              if (state.data?.serialSaleReady == true &&
                  widget.cart.lines.any(
                    (line) => !line.product.serialPolicyKnown,
                  )) {
                return const Text(
                  'Refresh the shelf and rebuild this basket to check numbered items.',
                );
              }
              if (_serials.isNotEmpty &&
                  state.data?.serialSaleReady == true &&
                  (scope == null || widget.branchId == null)) {
                return const Text(
                  'Assign a branch before selling numbered items.',
                );
              }
              if (_serials.isNotEmpty &&
                  state.data?.available == true &&
                  state.data?.serialSaleReady != true) {
                return const Text(
                  'Serial sales are unavailable. Refresh the till before taking cash.',
                );
              }
              if (state.data?.available != true) {
                return Column(
                  children: [
                    Text(
                      state.hasError
                          ? 'Could not check this till.'
                          : 'Cash sales are unavailable at this till.',
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _cashAvailable = _reviewTerms();
                      }),
                      child: const Text('Check again'),
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  Row(
                    children: [
                      method(
                        'tender-cash',
                        HugeIconsStroke.money01,
                        'Cash',
                        () => setState(() {
                          _problem = null;
                          _tax = state.data!.tax;
                          _stage = _Stage.cash;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    state.data!.testing
                        ? 'A testing business: the sale is recorded as a test.'
                        : 'Record cash received at the counter. No money moves in Azaman.',
                  ),
                ],
              );
            },
          );
          break;
        }
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                method('tender-momo', HugeIconsStroke.smartPhone01, 'MoMo', () {
                  setState(() {
                    _problem = null;
                    _stage = _Stage.phone;
                  });
                }),
                const SizedBox(width: 10),
                method(
                  'tender-azaman',
                  HugeIconsStroke.qrCode,
                  'Azaman code',
                  () => _start('AZAMAN_CODE'),
                ),
                const SizedBox(width: 10),
                method('tender-cash', HugeIconsStroke.money01, 'Cash', () {
                  setState(() {
                    _problem = null;
                    _stage = _Stage.cash;
                  });
                }),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Payments are in cedis. Cash is recorded, never moved by Azaman.',
              style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
            ),
          ],
        );
      case _Stage.cash:
        final given = _givenPesewas;
        final change = given == null ? null : given - _total;
        final error = tillSerialError(widget.cart.lines, _byLine);
        final frozen = _busy || _recoveringSerialSale;
        final chips = <(String, int)>[
          if (widget.demo || _tax != null) ('Exact', _total),
          for (final n in const [10, 20, 50, 100, 200])
            if (n * 100 > _total) ('GH₵ $n', n * 100),
        ].take(4).toList();
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.demo)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _tax == null
                      ? 'Tax is unknown. The amount and change shown are before tax. Check the final change on the receipt.'
                      : 'Subtotal ${ghsText(widget.cart.pesewas)} plus tax ${ghsText(_tax)}. The receipt confirms the final amount.',
                ),
              ),
            if (_serials.isNotEmpty) ...[
              const Text(
                'Check the physical items. Enter one serial number per line.',
              ),
              for (final entry in _serials.entries) ...[
                TillSerialField(
                  key: ValueKey('cash-serials-${entry.key}'),
                  controller: entry.value,
                  label:
                      '${widget.cart.lines[entry.key].product.name} × ${widget.cart.lines[entry.key].qty}',
                  readOnly: frozen,
                  onChanged: () => setState(() => _problem = null),
                ),
                if (widget.cart.lines[entry.key].words case final words?)
                  Text(words),
              ],
              if (error != null &&
                  _serials.values.any((field) => field.text.isNotEmpty))
                Semantics(liveRegion: true, child: Text(error)),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const ValueKey('cash-given'),
              readOnly: frozen,
              controller: _given,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() => _problem = null),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
              decoration: InputDecoration(
                labelText: 'Cash given (GH₵)',
                filled: true,
                fillColor: colors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in chips)
                  ActionChip(
                    key: ValueKey('cash-chip-${c.$1}'),
                    label: Text(c.$1),
                    onPressed: frozen
                        ? null
                        : () => setState(() {
                            _given.text = (c.$2 / 100).toStringAsFixed(2);
                            _problem = null;
                          }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              change == null
                  ? 'Change: —'
                  : change < 0
                  ? 'Short by ${ghsText(-change)}'
                  : 'Change: ${ghsText(change)}',
              key: const ValueKey('cash-change'),
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('cash-confirm'),
              label: _busy
                  ? 'Recording…'
                  : _recoveringSerialSale
                  ? 'Recover receipt'
                  : 'Record cash sale',
              tone: tone,
              onTap: _busy || error != null ? null : _cash,
            ),
          ],
        );
      case _Stage.phone:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('momo-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              onChanged: (_) => setState(() => _problem = null),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
              decoration: InputDecoration(
                labelText: 'Customer’s Mobile Money number',
                filled: true,
                fillColor: colors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('momo-send'),
              label: _busy ? 'Sending…' : 'Send prompt',
              tone: tone,
              onTap: _busy ? null : () => _start('MOMO'),
            ),
          ],
        );
      case _Stage.waiting:
        final i = _intent!;
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  Icon(
                    i.method == 'MOMO'
                        ? HugeIconsStroke.smartPhone01
                        : HugeIconsStroke.qrCode,
                    color: tone.seed,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      i.method == 'MOMO'
                          ? '${i.customerLabel}\nPrompt sent'
                          : 'Customer pays with their Azaman code',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (i.method == 'AZAMAN_CODE') ...[
              const SizedBox(height: 12),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  color: Colors.white,
                  child: QrImageView(
                    key: const ValueKey('intent-qr'),
                    data: 'azaman-till:v1:${i.id}',
                    size: 150,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            const WorkNote(
              key: ValueKey('intent-waiting'),
              kind: WorkNoteKind.pending,
              icon: HugeIconsStroke.clock01,
              text: 'Waiting for the customer to approve. Not paid yet.',
            ),
            const SizedBox(height: 8),
            Text(
              'The basket is locked and “Paid” shows only after the payment provider confirms. Customer pays in cedis; there is no USDC option for staff.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: WorkButton(
                    key: const ValueKey('intent-cancel'),
                    label: 'Cancel prompt',
                    kind: WorkButtonKind.quiet,
                    onTap: _busy ? null : _cancel,
                  ),
                ),
                if (i.method == 'MOMO') ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: WorkButton(
                      key: const ValueKey('intent-resend'),
                      label: 'Resend',
                      kind: WorkButtonKind.quiet,
                      onTap: _resend,
                    ),
                  ),
                ],
              ],
            ),
          ],
        );
      case _Stage.receipt:
        final r = _receipt!;
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const WorkNote(
              key: ValueKey('intent-paid'),
              kind: WorkNoteKind.confirmed,
              icon: HugeIconsStroke.checkmarkCircle02,
              text: 'Paid. Confirmed by the server.',
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.orderRef,
                    key: const ValueKey('receipt-ref'),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final l in r.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              [
                                '${l.product.name} ×${l.qty}',
                                ?l.words,
                              ].join(' · '),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Text(
                            ghsText(l.pesewas),
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Total',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        ghsText(r.pesewas ?? _total),
                        key: const ValueKey('receipt-total'),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  if (r.tax != null) Text('Includes tax of ${ghsText(r.tax)}'),
                  if (r.cashGiven != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Cash ${ghsText(r.cashGiven)} · Change ${ghsText(r.change)}',
                      key: const ValueKey('receipt-cash'),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (r.onPhone case final receipt?) ...[
              const SizedBox(height: 14),
              ReceiptForPhone(receipt: receipt, name: _customer),
            ],
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('receipt-new'),
              label: 'New sale',
              tone: tone,
              onTap: () => Navigator.of(context).pop(true),
            ),
            if (widget.mayUndo && r.orderId != null) ...[
              const SizedBox(height: 10),
              WorkButton(
                key: const ValueKey('receipt-undo'),
                label: 'Undo this sale',
                kind: WorkButtonKind.quiet,
                onTap: () => _undo(r),
              ),
            ],
          ],
        );
    }

    final title = switch (_stage) {
      _Stage.choose => widget.demo ? 'Amount due' : 'Subtotal before tax',
      _Stage.cash =>
        widget.demo
            ? 'Cash'
            : _tax == null
            ? 'Cash before tax'
            : 'Estimated total with tax',
      _Stage.phone => 'Mobile Money',
      _Stage.waiting => 'Amount due',
      _Stage.receipt => 'Sale complete',
    };

    return PopScope(
      canPop: _stage != _Stage.waiting && !_busy,
      child: Container(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (!receipt && _stage != _Stage.waiting)
                    IconButton(
                      key: const ValueKey('tender-close'),
                      tooltip: _stage == _Stage.choose
                          ? 'Close, keep the basket'
                          : 'Back to payment methods',
                      onPressed: _busy
                          ? null
                          : () {
                              if (_stage == _Stage.choose) {
                                Navigator.of(context).pop(false);
                              } else {
                                setState(() {
                                  _stage = _Stage.choose;
                                  _problem = null;
                                });
                              }
                            },
                      icon: Icon(
                        _stage == _Stage.choose
                            ? HugeIconsStroke.cancel01
                            : HugeIconsStroke.arrowLeft01,
                        color: colors.textPrimary,
                      ),
                    ),
                  const Spacer(),
                ],
              ),
              Center(
                child: Text(
                  title,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: Text(
                  ghsText(_total),
                  key: const ValueKey('tender-total'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              body,
              if (_problem != null) ...[
                const SizedBox(height: 12),
                Text(
                  _problem!,
                  key: const ValueKey('tender-problem'),
                  style: const TextStyle(
                    color: Color(0xFFC0392B),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
