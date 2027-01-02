import 'eat_visit_frame.dart';
import 'package:azaman/marketplace/shop/confirmed_fulfilment.dart';
import 'eat_guest_table.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/qr_scanner_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/presence/presence_session.dart';
import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_category_pill.dart';
import 'package:azaman/widgets/az_squircle.dart';
import 'package:azaman/widgets/marketplace/store_bag_route.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'eat_dish_photo.dart';
import 'eat_full_menu.dart';
import 'eat_item_sheet.dart';
import 'eat_menu.dart';
import 'eat_ordering.dart';
import 'eat_presence_gate.dart';
import 'eat_section_icons.dart';
import 'eat_table_join.dart';
import 'eat_visit_progress.dart';
import 'restaurant_order_mode.dart';

/// Preserve the restaurant's own section names and sequence. The popularity
/// rail repeats dishes, so it belongs in the storefront, not the meal.
List<EatSection> visitCourses(EatMenuData data) => data.sections
    .where((s) => s.id != eatMostOrderedId && s.items.isNotEmpty)
    .toList();

bool visitTableMatches(DineInTab tab, PresenceSession session) =>
    tab.businessProfileId == session.businessId &&
    tab.locationId == session.locationId &&
    tab.tableId?.isNotEmpty == true &&
    !tab.isRoomBill &&
    tab.status == 'OPEN' &&
    tab.billRequestedAt == null;

class EatVisit extends ConsumerStatefulWidget {
  const EatVisit({
    super.key,
    required this.page,
    required this.mode,
    this.locationId,
    this.onBill,
    this.saved,
  });
  final EatPageConfig page;
  final Map<String, EatDishDraft>? saved;
  final RestaurantOrderMode mode;
  final String? locationId;
  final ValueChanged<DineInTab>? onBill;
  @override
  ConsumerState<EatVisit> createState() => _VisitState();
}

typedef _Line = ({
  MenuItemView item,
  Map<String, String> choices,
  int qty,
  String? note,
  int price,
});

class _VisitState extends ConsumerState<EatVisit> {
  late List<EatSection> courses = visitCourses(widget.page.data);

  @override
  void didUpdateWidget(EatVisit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.page.data, widget.page.data)) return;
    final fresh = visitCourses(widget.page.data);
    // Keep the diner on the same course when the merchant changes the menu.
    int position(int old) {
      if (old < first) return old;
      if (old >= review) return first + fresh.length;
      final id = courses[old - first].id;
      final match = fresh.indexWhere((course) => course.id == id);
      return match < 0 ? old.clamp(first, first + fresh.length) : first + match;
    }

    index = position(index);
    furthest = position(furthest).clamp(index, first + fresh.length);
    courses = fresh;
    skipped.retainAll(fresh.map((course) => course.id));
  }

  late final account = ref.read(authProvider).user?.id;
  final number = TextEditingController();
  final scroll = ScrollController();
  final lines = <_Line>[];
  PresenceSession? presence;
  bool resumeVisit = true;
  Timer? expiry;
  DineInTab? tab;
  late final saved = widget.saved ?? <String, EatDishDraft>{};
  bool showSaved = false;
  bool manual = false, busy = false, menu = false, uncertain = false;
  final skipped = <String>{};
  int index = 0, furthest = 0, guests = 1;
  String? error, success;
  Timer? flash;
  bool get dine => widget.mode == RestaurantOrderMode.dineIn;
  int get first => dine ? 2 : 1;
  int get review => first + courses.length;
  List<String> get labels => [
    if (dine) 'Table',
    'Guests',
    for (final s in courses) s.title,
    'Review',
  ];
  bool get current => mounted && account == ref.read(authProvider).user?.id;
  bool get verified =>
      presence != null &&
      eatPresenceMatches(presence!, widget.page.business.id, widget.locationId);
  bool practice = false;
  String? practiceTable;
  bool get ready => practice
      ? practiceTable != null
      : verified && tab != null && visitTableMatches(tab!, presence!);
  @override
  void dispose() {
    flash?.cancel();
    expiry?.cancel();
    number.dispose();
    scroll.dispose();
    super.dispose();
  }

  void report(String message) {
    if (!mounted) return;
    setState(() {
      error = message;
      success = null;
    });
    AzamanHaptics.warn();
  }

  void reward(String message) {
    if (!mounted) return;
    flash?.cancel();
    setState(() {
      error = null;
      success = message;
    });
    AzamanHaptics.confirm();
    flash = Timer(const Duration(milliseconds: 1900), () {
      if (mounted) setState(() => success = null);
    });
  }

  void go(int next) {
    if (busy || next < 0 || next > review) return;
    if (dine && next > 0 && !ready) {
      resetSeat();
      return;
    }
    final forward = next > index;
    final old = index;
    setState(() {
      index = next;
      menu = false;
      error = null;
      success = null;
      if (next > furthest) furthest = next;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
    if (forward && old == first - 1) {
      reward(guests == 1 ? 'Ordering for one' : 'Ordering for $guests');
    }
    if (forward &&
        old >= first &&
        old < review &&
        lines.any(
          (l) => courses[old - first].items.any((item) => item.id == l.item.id),
        )) {
      reward('${labels[old]} saved');
    }
  }

  void resetSeat() {
    expiry?.cancel();
    resumeVisit = false;
    setState(() {
      index = 0;
      furthest = 0;
      menu = false;
      presence = null;
      tab = null;
      manual = false;
      number.clear();
    });
    report('Check your restaurant again before ordering.');
  }

  Future<void> join({required bool scan}) async {
    if (!current || busy) return;
    if (!verified) {
      resetSeat();
      return;
    }
    if (!scan && number.text.trim().isEmpty) {
      report('Enter your table number.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final token = scan
          ? await Navigator.of(context).push<String>(
              MaterialPageRoute(
                builder: (_) => const QrScannerScreen.pickTable(),
              ),
            )
          : null;
      if (!current || scan && token == null) return;
      if (!verified) {
        resetSeat();
        return;
      }
      final api = ref.read(apiClientProvider);
      final result = scan
          ? await joinTableByToken(api, token!, presenceSessionId: presence!.id)
          : await confirmEatSeat(api, presence!.id, number.text);
      if (!current) return;
      if (!verified || !visitTableMatches(result, presence!)) {
        report(
          'We couldn’t confirm this table at this branch. Please ask your waiter.',
        );
        return;
      }
      tab = result;
      ref.invalidate(myDineInTabsProvider);
      reward('Your table is confirmed');
    } on ApiException catch (e) {
      if (current && e.code == "PRESENCE_REQUIRED") {
        resetSeat();
        return;
      }
      if (current) {
        report(
          scan
              ? eatTableJoinRefusal(e.code, e.message)
              : 'No confirmed table found. Ask your waiter to open your bill and try again.',
        );
      }
    } catch (_) {
      if (current) report('Couldn’t check the table. Please try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static Widget _arrive(Widget child, Animation<double> progress) =>
      FadeTransition(
        opacity: progress,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, .018),
            end: Offset.zero,
          ).animate(progress),
          child: child,
        ),
      );

  Widget seatAction(
    String label,
    String hint,
    IconData icon,
    VoidCallback action,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Material(
      color: const Color(0xfff2ecdf),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: busy ? null : action,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        title: Text(
          label,
          style: TextStyle(color: lowerInk, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(hint, style: const TextStyle(fontSize: 13)),
        trailing: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: eatIvory,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: lowerInk),
        ),
      ),
    ),
  );
  Widget visitAction(String label, IconData icon, VoidCallback? onTap) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Opacity(
            opacity: onTap == null ? 0.58 : 1,
            child: AzCategoryPill(
              action: true,
              label: label,
              semantics: label,
              icon: icon,
              discColor: eatGold,
              discInk: lowerInk,
              selected: true,
              paper: eatIvory,
              ink: lowerInk,
              solid: lowerInk,
              onSolid: eatIvory,
              onTap: onTap,
            ),
          ),
        ),
      );
  Widget seat() {
    if (practice) {
      return Column(
        children: [
          heading('Practice visit'),
          const Text(
            'Simulated Presence. This visit stays on your phone and cannot send an order.',
          ),
          if (practiceTable != null)
            Text('Practice table $practiceTable')
          else ...[
            TextField(
              controller: number,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Practice table number',
              ),
            ),
            TextButton(
              onPressed: () {
                final n = int.tryParse(number.text.trim());
                if (n == null || n < 1) {
                  report('Enter a positive table number.');
                  return;
                }
                setState(() => practiceTable = n.toString());
                reward('Practice table selected');
              },
              child: const Text('Use practice table'),
            ),
          ],
        ],
      );
    }
    if (!verified) {
      return Column(
        children: [
          heading("Welcome to the table"),
          EatPresenceGate(
            resume: resumeVisit,
            ink: lowerInk,
            businessId: widget.page.business.id,
            locationId: widget.locationId,
            onVerified: (s) {
              if (!current ||
                  !eatPresenceMatches(
                    s,
                    widget.page.business.id,
                    widget.locationId,
                  )) {
                return;
              }
              setState(() => presence = s);
              expiry?.cancel();
              expiry = Timer(s.expiresAt!.difference(DateTime.now()), () {
                if (current &&
                    !busy &&
                    index == 0 &&
                    !menu &&
                    identical(presence, s)) {
                  resetSeat();
                }
              });
              AzamanHaptics.confirm();
            },
          ),
          if (widget.page.business.isTesting)
            TextButton(
              onPressed: () => setState(() => practice = true),
              child: const Text('Simulate Presence · test only'),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.transparent,
          child: ListTile(
            tileColor: const Color(0xffe1efdf),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            leading: const AzSquircle(
              side: 40,
              color: Color(0xff1d654a),
              child: Icon(HugeIconsStroke.tick02, color: Colors.white),
            ),
            title: Semantics(
              liveRegion: true,
              child: const Text('Azaman Presence detected'),
            ),
            subtitle: Text(presence!.branchName ?? presence!.businessName),
          ),
        ),
        if (ready)
          ListTile(
            title: Text(
              tab!.tableLabel == null
                  ? 'Table confirmed'
                  : 'Table ${tab!.tableLabel}',
            ),
            subtitle: const Text('Your bill is open'),
          )
        else ...[
          heading('Where are you sitting?'),
          seatAction(
            'Scan table QR',
            'Use the code on your table',
            HugeIconsStroke.qrCodeScan,
            () => join(scan: true),
          ),
          seatAction(
            manual ? 'Hide table number' : 'Enter table number',
            'Use a table opened by your waiter',
            HugeIconsStroke.restaurantTable,
            () => setState(() => manual = !manual),
          ),
          if (manual) ...[
            const Text('Ask your waiter to open a bill for you first.'),
            const SizedBox(height: 12),
            TextField(
              style: TextStyle(color: lowerInk),
              cursorColor: lowerInk,
              controller: number,
              enabled: !busy,
              maxLength: 32,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => join(scan: false),
              decoration: InputDecoration(
                counterText: '',
                labelText: 'Table number',
                labelStyle: TextStyle(color: lowerInk),
                floatingLabelStyle: TextStyle(color: lowerInk),
                fillColor: lowerInk.withValues(alpha: .08),
                filled: true,
                border: const OutlineInputBorder(
                  borderSide: BorderSide.none,
                  borderRadius: BorderRadius.all(Radius.circular(18)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: number,
              builder: (_, value, _) => visitAction(
                'Confirm my table',
                HugeIconsStroke.restaurantTable,
                busy || value.text.trim().isEmpty
                    ? null
                    : () => join(scan: false),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Color get lowerInk => eatInk(widget.page.business);
  Widget heading(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: 'DMSerifDisplay',
        fontSize: 31,
        letterSpacing: -.8,
        height: 1.12,
        color: lowerInk,
      ),
    ),
  );
  Widget party() => Column(
    children: [
      if (!dine && widget.onBill != null)
        EatModeSwitch(
          mode: widget.mode,
          colors: widget.page.ordering.colors,
          pickup: widget.page.pickup,
          delivery: widget.page.delivery,
          onChanged: widget.page.onMode,
        ),
      heading(dine ? 'How many at the table?' : 'How many are eating?'),
      const Text(
        'Include yourself. You can divide each dish into portions.',
        textAlign: TextAlign.center,
      ),
      EatGuestTable(
        guests: guests,
        ink: lowerInk,
        gold: eatGold,
        onLess: guests > 1 && lines.isEmpty
            ? () => setState(() => guests--)
            : null,
        onMore: guests < 8 && lines.isEmpty
            ? () => setState(() => guests++)
            : null,
      ),
      if (lines.isNotEmpty)
        const Text(
          'Remove your dishes before changing the guest count so portions stay with the right people.',
        ),
    ],
  );

  EatOrdering ordering(AzamanColors c) => EatOrdering(
    ref: ref,
    business: widget.page.business,
    dishes: widget.page.ordering.dishes,
    mode: widget.mode,
    colors: c,
    tab: tab,
    checkServices: true,
  );
  Future<void> choose(
    EatSection section,
    MenuItemView item,
    AzamanColors c,
  ) async {
    if (!current || busy) return;
    if (dine && !ready) {
      go(0);
      return;
    }
    final product = item.product;
    final order = ordering(c);
    if (product.hasOptions && !order.hasOptions(product)) {
      report('Dish choices are unavailable. Reopen the menu and try again.');
      return;
    }
    final result = await showEatDishDetail(
      context,
      item: item,
      section: section,
      colors: c,
      saved: saved[item.id],
      guests: guests,
      guided: true,
      unavailableReason: section.unavailableReason(item) ?? order.serviceIssue,
    );
    if (!mounted ||
        !current ||
        busy ||
        result == null ||
        result.draft.businessId != widget.page.business.id ||
        result.draft.productId != item.id) {
      return;
    }
    final draft = result.draft;
    if (result.action != EatDishAction.add) {
      setState(() {
        if (result.action == EatDishAction.remove) {
          saved.remove(item.id);
        } else {
          saved[item.id] = draft;
        }
      });
      return;
    }
    if (menu) toggleMenu();
    final choices = draft.selections, qty = draft.quantity, note = draft.note;
    if (!dine) {
      unawaited(
        order.add(
          context,
          product,
          choices,
          qty,
          note: note,
          onAdded: () {
            if (current) {
              saved.remove(item.id);
              reward('${product.name} added');
            }
          },
        ),
      );
      return;
    }
    if (!ready) {
      resetSeat();
      return;
    }
    final price = cediPesewas(
      EatItemQuote.of(
        product: product,
        dish: item.dish,
        selections: choices,
      ).unitGhs,
    );
    if (price == null || price <= 0) {
      report('A confirmed cedi price is required.');
      return;
    }
    lines.add((
      item: item,
      choices: Map<String, String>.of(choices),
      qty: qty,
      note: note,
      price: price * qty,
    ));
    saved.remove(item.id);
    reward('${product.name} added');
  }

  void openBill() {
    final bill = tab;
    if (!current || bill == null || practice) return;
    if (widget.onBill != null) {
      widget.onBill!(bill);
    } else {
      Navigator.pop(context, bill);
    }
  }

  Future<void> send() async {
    if (practice) return;
    if (!current || busy || uncertain || lines.isEmpty) return;
    if (!ready) {
      resetSeat();
      return;
    }
    final id = tab!.id;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      while (lines.isNotEmpty) {
        if (!current) return;
        if (!ready) {
          report('Session expired. Check your bill before ordering again.');
          uncertain = true;
          return;
        }
        final line = lines.first;
        final saved = await ref
            .read(dineInTabProvider(id).notifier)
            .addItem(
              id,
              presenceSessionId: presence!.id,
              productId: line.item.product.id,
              selection: line.choices,
              quantity: line.qty,
              note: line.note,
            );
        if (!current) return;
        if (saved == null) {
          uncertain = true;
          report(
            'We couldn’t confirm ${line.item.product.name}. Check your bill with the waiter before ordering again.',
          );
          return;
        }
        setState(() => lines.removeAt(0));
        ref.invalidate(myDineInTabsProvider);
      }
      if (mounted && current) {
        AzamanHaptics.confirm();
        openBill();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget course(EatSection section, AzamanColors c) {
    final picks = section.items
        .where((item) => saved.containsKey(item.id))
        .toList();
    final items = [
      ...picks,
      ...section.items.where((item) => !saved.containsKey(item.id)),
    ];
    Widget dish(MenuItemView item) {
      final p = item.product;
      final reason = section.unavailableReason(item);
      return Semantics(
        button: true,
        child: InkWell(
          onTap: () => choose(section, item, c),
          borderRadius: BorderRadius.circular(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(22)),
                    child: SizedBox(
                      width: double.infinity,
                      height: 138,
                      child: EatDishPicture(
                        product: p,
                        icon: section.icon,
                        colors: c,
                        height: 138,
                        greyed: reason != null,
                      ),
                    ),
                  ),
                  if (reason == null)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: AzSquircle(
                        side: 36,
                        color: c.surface,
                        child: Icon(
                          HugeIconsStroke.add01,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                p.name,
                style: TextStyle(
                  fontFamily: 'DMSerifDisplay',
                  fontSize: 20,
                  color: c.textPrimary,
                ),
              ),
              if (p.description?.trim().isNotEmpty == true)
                Text(
                  p.description!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.textSecondary),
                ),
              if (saved[item.id] case final pick?)
                Text(
                  'Saved · Qty ${pick.quantity}',
                  key: ValueKey('course-pick-${item.id}'),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                reason ??
                    saved[item.id]?.currentTotal(item) ??
                    cataloguePriceLabel(p),
                style: TextStyle(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(picks.isEmpty ? 'What would you like?' : 'Review your picks'),
        if (picks.isNotEmpty)
          const Text(
            'Tap a saved dish to check your choices and add it to your order.',
          ),
        const SizedBox(height: 8),
        if (section.description?.isNotEmpty == true)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(section.description!),
          ),
        for (int i = 0; i < items.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: dish(items[i])),
                if (i + 1 < items.length) ...[
                  const SizedBox(width: 14),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: dish(items[i + 1]),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  String money(int amount) =>
      AzMoney.ghsExact(pesewasToGhsString(amount)) ?? '—';
  String subtotal(List<CartItem> basket) {
    if (dine) return money(lines.fold<int>(0, (sum, line) => sum + line.price));
    var total = 0;
    for (final item in basket) {
      final price = cediPesewas(item.lineTotalGhs);
      if (price == null) return '—';
      total += price;
    }
    return money(total);
  }

  Widget courseReview(List<CartItem> basket) {
    final ordered = <String, int>{};
    void include(String id, int quantity) =>
        ordered.update(id, (n) => n + quantity, ifAbsent: () => quantity);
    if (dine) {
      for (final line in lines) {
        include(line.item.product.id, line.qty);
      }
    } else {
      for (final item in basket) {
        include(item.productId, item.quantity);
      }
    }
    final times = <String, int>{};
    for (final s in courses) {
      for (final item in s.items) {
        final mins = item.product.preparationMins;
        if (ordered.containsKey(item.product.id) && mins != null && mins > 0) {
          times[item.product.id] = mins;
        }
      }
    }
    final longest = times.values.fold<int>(0, (a, b) => a > b ? a : b);
    Widget sectionRow(int i) {
      final section = courses[i];
      final products = section.items.map((e) => e.product.id).toSet();
      final qty = products.fold<int>(0, (sum, id) => sum + (ordered[id] ?? 0));
      final picks = section.items
          .where((e) => saved.containsKey(e.id))
          .map((e) => e.product.name)
          .toList();
      final description = [
        if (qty > 0)
          '$qty added'
        else if (skipped.contains(section.id))
          'Skipped'
        else if (picks.isEmpty)
          'Not selected',
        if (picks.isNotEmpty) 'Saved only · ${picks.join(", ")}',
      ];
      return ListTile(
        key: ValueKey('review-course-${section.id}'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          qty > 0 ? HugeIconsStroke.checkmarkCircle02 : section.icon,
        ),
        title: Text(section.title),
        subtitle: Text(description.join(' · ')),
        trailing: const Icon(HugeIconsStroke.arrowRight01),
        onTap: () => go(first + i),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ordered.isNotEmpty) ...[
          Text(
            'Dish subtotal · ${subtotal(basket)}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          Text(
            times.length == ordered.length
                ? 'Longest listed prep · $longest min. Kitchen timing may vary.'
                : 'Prep time · —',
          ),
        ],
        for (var i = 0; i < courses.length; i++) sectionRow(i),
      ],
    );
  }

  Widget summary(List<CartItem> basket) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading('Everything right?'),
      if (!busy && !uncertain) courseReview(basket),
      if (dine) ...[
        if (lines.isEmpty)
          const Text('Choose a dish from the menu to get started.'),
        for (final line in lines)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${line.qty} × ${line.item.product.name}'),
            subtitle: Text(
              [if (line.note != null) line.note!, money(line.price)].join('\n'),
            ),
            trailing: IconButton(
              tooltip: 'Remove dish',
              onPressed: busy || uncertain
                  ? null
                  : () => setState(() => lines.remove(line)),
              icon: const Icon(HugeIconsStroke.minusSignCircle),
            ),
          ),
        if (!uncertain && lines.isNotEmpty)
          const Text(
            'Sends each item to your table bill. The restaurant confirms service and any additional charges.',
          ),
      ] else ...[
        if (basket.isEmpty) const Text('Your tray is empty.'),
        for (final item in basket)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${item.quantity} × ${item.name}'),
            subtitle: item.request == null ? null : Text(item.request!),
            trailing: Text(
              AzMoney.ghsExact(cediTimes(item.unitPriceGhs, item.quantity)) ??
                  '—',
            ),
          ),
      ],
      if (!busy && !uncertain)
        TextButton(
          onPressed: toggleMenu,
          child: const Text('Add another dish'),
        ),
    ],
  );
  void finishMenu() {
    if (index >= first) {
      final pending = courses.indexWhere(
        (s) => s.items.any((item) => saved.containsKey(item.id)),
      );
      if (pending >= 0 && first + pending < index) {
        go(first + pending);
        return;
      }
    }
    toggleMenu();
  }

  void toggleMenu() {
    setState(() {
      menu = !menu;
      showSaved = false;
      error = null;
      success = null;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void previous() {
    if (busy) return;
    if (menu) {
      toggleMenu();
      return;
    }
    if (index > 0 && !uncertain) {
      go(index - 1);
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(authProvider).user?.id != account) {
      return const AzTwoTonePage(
        title: 'Your visit',
        body: Center(
          child: Text('Reopen this visit with the original account.'),
        ),
      );
    }
    // Keep the confirmed service alive while browsing and revisiting courses.
    if (!dine) {
      ref.watch(eatOptionsFor(widget.page.business));
    }
    if (menu) {
      return EatFullMenu(
        page: widget.page,
        saved: saved,
        onBack: toggleMenu,
        onStart: finishMenu,
        backLabel: saved.isEmpty ? 'Back to ${labels[index]}' : 'Done',
        confirmTable: dine && !ready,
        initialShortlist: showSaved,
      );
    }
    final c = AzTwoTone.of(ref.watch(themeProvider)).lower.copyWith(
      isDark: false,
      textPrimary: lowerInk,
      textSecondary: const Color(0xff655d58),
      surface: eatIvory,
      background: eatIvory,
      accent: lowerInk,
    );
    final cart = ref.watch(cartProvider);
    final basket = cart.businessProfileId == widget.page.business.id
        ? cart.items
        : <CartItem>[];
    final hasItems = dine ? lines.isNotEmpty : basket.isNotEmpty;
    final duration = AzMotion.duration(
      context,
      AzControlMotion.of(context, ref).selection,
    );
    final isCourse = index >= first && index < review;
    final currentSection = isCourse ? courses[index - first] : null;
    final added =
        currentSection != null &&
        currentSection.items.any(
          (i) => dine
              ? lines.any((l) => l.item.id == i.id)
              : basket.any((b) => b.productId == i.product.id),
        );
    String action;
    VoidCallback? next;
    if (dine && index == 0) {
      action = 'Continue';
      if (ready) next = () => go(1);
    } else if (index == review) {
      action = uncertain
          ? 'Check table bill'
          : !hasItems
          ? 'Choose dishes'
          : dine
          ? 'Send to kitchen'
          : 'Review tray';
      next = uncertain
          ? openBill
          : !hasItems
          ? toggleMenu
          : dine
          ? send
          : () => openStoreBag(context);
    } else {
      action = isCourse && !added
          ? 'Skip ${labels[index]}'
          : 'Continue to ${labels[index + 1]}';
      next = () {
        if (currentSection != null) {
          if (!added) {
            skipped.add(currentSection.id);
          } else {
            skipped.remove(currentSection.id);
          }
        }
        go(index + 1);
      };
    }
    if (practice && index == review && !menu && hasItems) {
      action = 'End practice visit';
      next = () => Navigator.maybePop(context);
    }
    final atSeat = dine && index == 0;
    return PopScope<Object?>(
      canPop:
          !busy &&
          !menu &&
          (index == 0 ||
              uncertain ||
              (practice && index == review && hasItems)),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) previous();
      },
      child: EatVisitFrame(
        business: widget.page.business,
        step: index,
        duration: duration,
        subtitle: [
          if (practice)
            'Practice'
          else if (tab?.tableLabel != null)
            'Table ${tab!.tableLabel!}'
          else
            widget.mode.label,
          if (index >= first || guests > 1)
            guests == 1 ? '1 guest' : '$guests guests',
        ].join(' · '),
        onBack: previous,
        menu: menu,
        toggle: busy || uncertain ? null : toggleMenu,
        progress: IgnorePointer(
          ignoring: busy || uncertain,
          child: EatVisitProgress(
            labels: labels,
            current: index,
            furthest: furthest,
            onStep: go,
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                children: [
                  if (saved.isNotEmpty && !uncertain)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () {
                              setState(() {
                                showSaved = true;
                                menu = true;
                              });
                            },
                      child: Text('Shortlist (${saved.length})'),
                    ),
                  AnimatedSwitcher(
                    duration: duration,
                    switchInCurve: Curves.easeOutCubic,
                    transitionBuilder: _arrive,
                    child: KeyedSubtree(
                      key: ValueKey((menu, index)),
                      child: atSeat
                          ? seat()
                          : index == first - 1
                          ? party()
                          : currentSection != null
                          ? course(currentSection, c)
                          : summary(basket),
                    ),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != null || success != null)
                      Semantics(
                        liveRegion: true,
                        child: AnimatedSize(
                          duration: duration,
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                TweenAnimationBuilder<double>(
                                  key: ValueKey((error, success)),
                                  duration: duration,
                                  tween: Tween(
                                    begin: error == null ? 0.65 : 1,
                                    end: 1,
                                  ),
                                  curve: Curves.easeOutBack,
                                  builder: (_, t, child) =>
                                      Transform.scale(scale: t, child: child),
                                  child: Icon(
                                    error == null
                                        ? HugeIconsStroke.checkmarkCircle02
                                        : HugeIconsStroke.informationCircle,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: Text(error ?? success!)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (isCourse && !menu && !busy)
                      TextButton(
                        onPressed: () => go(review),
                        child: Text(
                          hasItems
                              ? 'Review · ${subtotal(basket)}'
                              : 'Preview order',
                        ),
                      ),

                    if (atSeat && !ready && !menu)
                      visitAction(
                        'Browse the menu',
                        HugeIconsStroke.menuRestaurant,
                        busy ? null : toggleMenu,
                      ),
                    if (!atSeat || ready || menu)
                      visitAction(
                        busy ? 'Checking…' : action,
                        menu
                            ? HugeIconsStroke.arrowLeft01
                            : index == review && hasItems
                            ? HugeIconsStroke.servingFood
                            : HugeIconsStroke.arrowRight01,
                        busy ? null : next,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
