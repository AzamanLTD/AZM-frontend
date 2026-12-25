// AZAMAN — BILLS (Hub)
//
// The Home Bills bubble lands here. What this screen can offer is decided by
// the SERVER, not by this file: a biller catalogue that the backend reports it
// can actually reach, and nothing invented when it reports none.
//
// The Hub wears Home's two tones (AzTwoToneFrame), as ONE scroll:
//   • upper (the mode's panel): what is owed and what is next — only the
//     bills the server reports as due, or the member's OWN reminder day on a
//     saved bill (never presented as the biller's date) — and the main
//     actions. When bill payments are not live, the upper says so plainly.
//   • lower (the card's tone): saved bills, find a biller, requests received
//     and sent, recently paid.
//
// Each section is driven by [billsHubProvider], so when the HTTP gateway lands
// nothing here changes — a section simply stops being empty. A failed read is
// shown as a failed read, never as "you have no bills".
//
// Deliberately NOT done here: no hardcoded billers from a provider's published
// guide, no sample accounts, no sample amounts, no placeholder "recent
// payments", no outstanding claim the server did not make.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/services/bills/bills_gateway.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/bills/bills_ui.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/home/home_module_figures.dart'
    show billReminderCycle;
import 'package:azaman/widgets/home/money_lock_surface.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class BillsHomeScreen extends ConsumerStatefulWidget {
  const BillsHomeScreen({super.key});

  @override
  ConsumerState<BillsHomeScreen> createState() => _BillsHomeScreenState();
}

class _BillsHomeScreenState extends ConsumerState<BillsHomeScreen> {
  late Future<BillsAvailability> _availability;

  @override
  void initState() {
    super.initState();
    _availability = ref.read(billsGatewayProvider).availability();
  }

  Future<void> _refresh() async {
    setState(() {
      _availability = ref.read(billsGatewayProvider).availability();
    });
    ref.invalidate(billsHubProvider);
    ref.invalidate(savedBillAccountsProvider);
    try {
      await _availability;
    } catch (_) {
      // The unavailable state below says so; the pull just ends.
    }
  }

  @override
  Widget build(BuildContext context) {
    final gateway = ref.watch(billsGatewayProvider);
    return FutureBuilder<BillsAvailability>(
      future: _availability,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _BillsFrame(
            onRefresh: _refresh,
            upper: (context, tone) => Padding(
              padding: const EdgeInsets.fromLTRB(20, 30, 20, 30),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: tone.upper.textSecondary,
                  ),
                ),
              ),
            ),
            lower: (context, tone) => const SizedBox.shrink(),
          );
        }
        if (snapshot.hasError ||
            snapshot.data == null ||
            !snapshot.data!.isAvailable) {
          return _UnavailableState(onRefresh: _refresh);
        }
        return _AvailableState(
          availability: snapshot.data!,
          isDemo: gateway.isDemo,
          onRefresh: _refresh,
        );
      },
    );
  }
}

/// The Bills page's frame: the same title, keys and refresh in every state.
class _BillsFrame extends StatelessWidget {
  const _BillsFrame({
    required this.onRefresh,
    required this.upper,
    required this.lower,
  });

  final Future<void> Function() onRefresh;
  final Widget Function(BuildContext, AzTwoTone) upper;
  final Widget Function(BuildContext, AzTwoTone) lower;

  @override
  Widget build(BuildContext context) {
    return AzTwoToneFrame(
      doodles: DoodlePage.bills,
      title: 'Bills',
      showBack: true,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AzRoutes.shell);
        }
      },
      titleKey: const ValueKey('bills-title'),
      scrollKey: const ValueKey('bills-scroll'),
      onRefresh: onRefresh,
      upper: upper,
      lower: lower,
    );
  }
}

/// The honest state. It says what is true, offers no dead ends, and invents
/// nothing.
class _UnavailableState extends StatelessWidget {
  const _UnavailableState({required this.onRefresh});

  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return _BillsFrame(
      onRefresh: onRefresh,
      upper: (context, tone) {
        final colors = tone.upper;
        return Padding(
          key: const ValueKey('bills-unavailable'),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: ShapeDecoration(
                  color: tone.chipFill,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(34),
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  HugeIconsSolid.invoice01,
                  size: 24,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Bill payments are not available yet',
                style: AzText.titleL.copyWith(color: colors.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                'Electricity, water, television and internet billers appear '
                'here once we can pay them. Nothing is charged, and nothing '
                'can be paid, until then.',
                style: AzText.body.copyWith(
                  color: colors.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        );
      },
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: AzFrameCard(
          child: Row(
            children: [
              Icon(
                HugeIconsSolid.note01,
                size: 18,
                color: tone.lowerSecondaryInk,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Your saved bills will live here. Pull down to check again.',
                  style: AzText.bodyS.copyWith(
                    color: tone.lowerSecondaryInk,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reachable billers and the member's own bills, exactly as the server reports
/// them.
class _AvailableState extends ConsumerStatefulWidget {
  const _AvailableState({
    required this.availability,
    required this.isDemo,
    required this.onRefresh,
  });

  final BillsAvailability availability;
  final bool isDemo;
  final Future<void> Function() onRefresh;

  @override
  ConsumerState<_AvailableState> createState() => _AvailableStateState();
}

class _AvailableStateState extends ConsumerState<_AvailableState> {
  /// Rename, primary and delete, against the routes the backend publishes.
  /// Each refreshes the hub so the list is the SERVER's answer rather than an
  /// optimistic guess, and a failure is reported in place.
  Future<void> _manageAccount(SavedBillAccount account, String choice) async {
    final gateway = ref.read(billsGatewayProvider);
    try {
      switch (choice) {
        case 'rename':
          final name = await _askName(account);
          if (name == null || !mounted) return;
          await gateway.updateAccount(accountId: account.id, alias: name);
          break;
        case 'primary':
          await gateway.updateAccount(
            accountId: account.id,
            isPrimary: !account.isPrimary,
          );
          break;
        case 'delete':
          if (!mounted) return;
          final confirmed = await _confirmDelete(account);
          if (confirmed != true) return;
          await gateway.removeAccount(account.id);
          break;
      }
      ref.invalidate(billsHubProvider);
      ref.invalidate(savedBillAccountsProvider);
      if (!mounted) return;
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is BillsUnavailableException
                ? (e.message ?? 'That change was not saved.')
                : 'That change was not saved. Nothing was charged.',
          ),
        ),
      );
    }
  }

  Future<String?> _askName(SavedBillAccount account) async {
    final controller = TextEditingController(text: account.alias ?? '');
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name this bill'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'My Apartment',
            labelText: 'Name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(
              controller.text.trim().isEmpty ? null : controller.text.trim(),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _confirmDelete(SavedBillAccount account) => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Remove this bill?'),
      // The masked reference is the only identifier ever shown, and it is the
      // server's own mask: the decrypted number never reaches this screen.
      content: Text(
        '${account.displayName} (${account.identifierMasked}) will be removed '
        'from your saved bills. Nothing is paid, cancelled or closed with the '
        'biller.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Keep it'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );

  /// True only when some saved bill could actually be PAID, since that is what
  /// asking a contact leads to. No published service carries the payment
  /// capability yet, so in production this is false and the section is a plan
  /// rather than an entry point to a flow that cannot finish.
  bool get _canAskAContact {
    // Reading this provider is itself a private act: while locked nothing is
    // loaded, and the honest answer is "not offered".
    if (!ref.watch(moneyAccessProvider).canViewMoney) return false;
    final accounts =
        ref.watch(billsHubProvider).valueOrNull?.savedAccounts ??
        const <SavedBillAccount>[];
    return accounts.any((a) => a.canPay);
  }

  @override
  Widget build(BuildContext context) {
    // The gate below hides the widget; this condition stops the FETCH. A locked
    // member must never cause a saved-account request, so the private provider
    // is not watched at all until money is open.
    final canViewMoney = ref.watch(moneyAccessProvider).canViewMoney;
    final hub = canViewMoney
        ? ref.watch(billsHubProvider)
        : AsyncValue<BillsHubSnapshot>.data(BillsHubSnapshot.empty);

    return _BillsFrame(
      onRefresh: widget.onRefresh,
      upper: (context, tone) => _buildUpper(tone, hub, canViewMoney),
      lower: (context, tone) => _buildLower(tone, hub, canViewMoney),
    );
  }

  /// Airtime and data, as the server reports it (Ghana's most used bill):
  /// a first-class action when the server lists the category, "soon" while
  /// it has no biller to save against.
  BillsCategory? get _airtimeCategory {
    for (final c in widget.availability.categories) {
      final id = c.id.toLowerCase();
      if (id.contains('airtime') || c.label.toLowerCase().contains('airtime')) {
        return c;
      }
    }
    return null;
  }

  // ── UPPER: what is owed, what is next, and the main actions ────────────

  Widget _buildUpper(
    AzTwoTone tone,
    AsyncValue<BillsHubSnapshot> hub,
    bool canViewMoney,
  ) {
    final colors = tone.upper;
    final canAsk = _canAskAContact;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.isDemo) const BillsDemoBanner(),
          _OwedPanel(tone: tone, hub: hub, canViewMoney: canViewMoney),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 92,
                child: AzFrameAction(
                  key: const ValueKey('bills-action-add'),
                  icon: HugeIconsSolid.add01,
                  label: 'Add a bill',
                  semanticLabel: 'Save a bill from a biller',
                  primary: true,
                  onTap: () => context.push('${AzRoutes.bills}/add'),
                ),
              ),
              if (_airtimeCategory != null) ...[
                SizedBox(
                  width: 92,
                  child: AzFrameAction(
                    key: const ValueKey('bills-action-airtime'),
                    icon: HugeIconsSolid.smartPhone01,
                    label: _airtimeCategory!.billerCount > 0
                        ? 'Airtime'
                        : 'Airtime \u00B7 soon',
                    semanticLabel: _airtimeCategory!.billerCount > 0
                        ? 'Save a phone number for airtime and data'
                        : 'Airtime and data are not available yet',
                    onTap: _airtimeCategory!.billerCount > 0
                        ? () => context.push(
                            '${AzRoutes.bills}/add?category=${_airtimeCategory!.id}',
                          )
                        : null,
                  ),
                ),
              ],
              SizedBox(
                width: 92,
                child: AzFrameAction(
                  key: const ValueKey('bills-action-ask'),
                  icon: HugeIconsSolid.share08,
                  label: 'Ask a contact',
                  semanticLabel: 'Ask a contact to pay a saved bill',
                  onTap: canAsk
                      ? () => context.push('${AzRoutes.bills}/request')
                      : null,
                ),
              ),
            ],
          ),
          if (!canAsk) ...[
            const SizedBox(height: 10),
            Text(
              'Asking a contact to pay is coming later: it needs the payment '
              'routes, which are not connected yet.',
              key: const ValueKey('bills-ask-later'),
              style: AzText.bodyS.copyWith(
                color: colors.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── LOWER: the member's bills and the catalogue ─────────────────────────

  Widget _buildLower(
    AzTwoTone tone,
    AsyncValue<BillsHubSnapshot> hub,
    bool canViewMoney,
  ) {
    final colors = tone.lower;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Coming up: the member's own reminders, soonest first ───────
          // Only saved bills with a reminder day the member set. Billers send
          // no due dates or amounts here, so none are shown.
          if (canViewMoney)
            ...(() {
              final snap = hub.valueOrNull;
              final rows = snap == null
                  ? const <(SavedBillAccount, DateTime)>[]
                  : billsComingUp(snap.savedAccounts, DateTime.now());
              if (rows.isEmpty) return const <Widget>[];
              return <Widget>[
                BillsSection(
                  title: 'COMING UP',
                  subtitle:
                      'Reminders you set. Billers do not send due dates or '
                      'amounts, so none are shown.',
                  child: Column(
                    key: const ValueKey('bills-coming-up'),
                    children: [
                      for (final r in rows) ...[
                        _ComingUpRow(
                          tone: tone,
                          account: r.$1,
                          next: r.$2,
                          onTap: () =>
                              context.push('${AzRoutes.bills}/pay/${r.$1.id}'),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ];
            })(),

          // ── The member's own bills ────────────────────────────────────
          MoneyLockGate(
            message: 'Your saved bills are locked',
            child: BillsSection(
              title: 'YOUR BILLS',
              child: hub.when(
                loading: () => _Loading(colors: colors),
                error: (_, _) => BillsEmptyNote(
                  icon: HugeIconsSolid.wifiError01,
                  text:
                      "We couldn't load your bills just now. That is not the "
                      'same as having none — pull down to try again.',
                ),
                data: (snapshot) {
                  if (snapshot.savedAccounts.isEmpty) {
                    return BillsEmptyNote(
                      icon: HugeIconsSolid.note01,
                      text:
                          'No saved bills yet. Find a biller below and save a '
                          'service reference; it lives here, marked unverified '
                          'until a provider can confirm it.',
                    );
                  }
                  return Column(
                    children: [
                      for (final account in snapshot.savedAccounts) ...[
                        BillsAccountTile(
                          title: account.displayName,
                          subtitle: account.isPrimary
                              ? '${account.billerName} · Primary'
                              : account.billerName,
                          maskedIdentifier: account.identifierMasked,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (account.verificationStatus == 'UNVERIFIED')
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Text(
                                    'Unverified',
                                    style: AzText.caption.copyWith(
                                      color: colors.textTertiary,
                                    ),
                                  ),
                                ),
                              // Rename, primary and delete sit behind the server's PATCH/DELETE
                              // routes. Nothing here edits the identifier: only the member's own
                              // label, the primary marker, or the whole reference.
                              PopupMenuButton<String>(
                                key: ValueKey('bill-actions-${account.id}'),
                                tooltip: 'Manage ${account.displayName}',
                                icon: Icon(
                                  HugeIconsSolid.moreHorizontal,
                                  size: 20,
                                  color: colors.textTertiary,
                                ),
                                onSelected: (choice) =>
                                    _manageAccount(account, choice),
                                itemBuilder: (context) => [
                                  const PopupMenuItem(
                                    value: 'rename',
                                    child: Text('Rename'),
                                  ),
                                  PopupMenuItem(
                                    value: 'primary',
                                    child: Text(
                                      account.isPrimary
                                          ? 'Remove primary'
                                          : 'Make primary',
                                    ),
                                  ),
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Remove this bill'),
                                  ),
                                ],
                              ),
                              Icon(
                                HugeIconsSolid.arrowRight01,
                                size: 18,
                                color: colors.textTertiary,
                              ),
                            ],
                          ),
                          onTap: () => context.push(
                            '${AzRoutes.bills}/pay/${account.id}',
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),

          // The locked note replaces YOUR BILLS without that section's own
          // spacing; give it air before the next heading.
          if (!canViewMoney) const SizedBox(height: 20),

          // ── Find a biller ─────────────────────────────────────────────
          BillsSection(
            title: 'FIND A BILLER',
            child: Column(
              children: [
                for (final category in widget.availability.categories) ...[
                  _CategoryRow(
                    category: category,
                    colors: colors,
                    onTap: category.billerCount == 0
                        ? null
                        : () => context.push(
                            '${AzRoutes.bills}/add?category=${category.id}',
                          ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),

          // ── Requests from contacts ────────────────────────────────────
          // Private section: not built while locked.
          if (canViewMoney)
            BillsSection(
              title: 'REQUESTS',
              subtitle: 'A contact can ask you to pay a bill they saved.',
              child: hub.when(
                loading: () => _Loading(colors: colors),
                error: (_, _) =>
                    BillsEmptyNote(text: "We couldn't load requests just now."),
                data: (snapshot) {
                  if (snapshot.requests.isEmpty) {
                    return BillsEmptyNote(
                      icon: HugeIconsSolid.userCheck01,
                      text: 'Nothing waiting on you.',
                    );
                  }
                  return Column(
                    children: [
                      for (final request in snapshot.requests) ...[
                        _RequestRow(
                          request: request,
                          colors: colors,
                          onTap: () => context.push(
                            '${AzRoutes.bills}/request/${request.id}',
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  );
                },
              ),
            ),

          // ── Recently paid ─────────────────────────────────────────────
          // Private section: not built while locked.
          if (canViewMoney)
            BillsSection(
              title: 'RECENTLY PAID',
              child: hub.when(
                loading: () => _Loading(colors: colors),
                error: (_, _) => BillsEmptyNote(
                  text: "We couldn't load your receipts just now.",
                ),
                data: (snapshot) {
                  if (snapshot.recentPayments.isEmpty) {
                    return BillsEmptyNote(
                      icon: HugeIconsSolid.invoice01,
                      text:
                          'Payments you make will show here with the '
                          "provider's own reference.",
                    );
                  }
                  return Column(
                    children: [
                      for (final receipt in snapshot.recentPayments) ...[
                        _ReceiptRow(receipt: receipt, colors: colors),
                        const SizedBox(height: 8),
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
}

/// What is owed and what is next, on the upper tone. Only two sources count:
/// the bills the SERVER reports as due, and the reminder day the MEMBER set on
/// a saved bill (never presented as the biller's date). Locked: nothing
/// private is read or shown.
class _OwedPanel extends StatelessWidget {
  const _OwedPanel({
    required this.tone,
    required this.hub,
    required this.canViewMoney,
  });

  final AzTwoTone tone;
  final AsyncValue<BillsHubSnapshot> hub;
  final bool canViewMoney;

  @override
  Widget build(BuildContext context) {
    final colors = tone.upper;
    String eyebrow = 'Next due';
    String headline;
    String? detail;
    IconData icon = HugeIconsSolid.calendar03;
    VoidCallback? onTap;

    if (!canViewMoney) {
      icon = HugeIconsSolid.lockKey;
      headline = 'Locked';
      detail = 'Tap to unlock and see what is due on your bills.';
      onTap = () => askForMoney(context);
    } else if (hub.isLoading && !hub.hasValue) {
      headline = '—';
    } else if (hub.hasError && !hub.hasValue) {
      headline = '—';
      detail = "We couldn't load your bills just now.";
    } else {
      final snapshot = hub.valueOrNull ?? BillsHubSnapshot.empty;
      final due = snapshot.outstanding;
      if (due.isNotEmpty) {
        eyebrow = 'Due now';
        icon = HugeIconsSolid.alertCircle;
        headline = due.length == 1
            ? due.first.displayName
            : '${due.length} bills due';
        detail = due.length == 1
            ? '${due.first.billerName} says a payment is due.'
            : due.map((a) => a.displayName).join(', ');
        final first = due.first;
        onTap = () => context.push('${AzRoutes.bills}/pay/${first.id}');
      } else {
        final next = _nearestReminder(snapshot.savedAccounts, DateTime.now());
        if (next != null) {
          eyebrow = 'Your next reminder';
          headline = next.$1.displayName;
          detail = '${_dueWords(next.$2)} · the day you set, not the biller';
          final account = next.$1;
          onTap = () => context.push('${AzRoutes.bills}/pay/${account.id}');
        } else {
          headline = snapshot.savedAccounts.isEmpty
              ? 'No bills saved'
              : 'No due dates yet';
          detail = snapshot.savedAccounts.isEmpty
              ? 'Save a bill to keep it one tap away.'
              : 'Billers do not send due dates here. Set a reminder day '
                    'on a saved bill to see it.';
        }
      }
    }

    final body = Container(
      key: const ValueKey('bills-owed'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: ShapeDecoration(
        color: tone.chipFill,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(40),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: ShapeDecoration(
              color: tone.upperFill,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 19, color: colors.textPrimary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eyebrow,
                  style: AzText.label.copyWith(color: colors.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.titleL.copyWith(color: colors.textPrimary),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    detail,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.bodyS.copyWith(
                      color: colors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 8),
            Icon(
              HugeIconsSolid.arrowRight01,
              size: 18,
              color: colors.textSecondary,
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return body;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: body,
    );
  }

  /// The saved bill whose member-set reminder day comes soonest, with the
  /// date it next falls on.
  static (SavedBillAccount, DateTime)? _nearestReminder(
    List<SavedBillAccount> accounts,
    DateTime now,
  ) {
    (SavedBillAccount, DateTime)? best;
    for (final a in accounts) {
      final day = a.reminderDayOfMonth;
      if (day == null || day < 1 || day > 31) continue;
      final next = billReminderCycle(day, now).next;
      if (best == null || next.isBefore(best.$2)) best = (a, next);
    }
    return best;
  }

  static String _dueWords(DateTime next) {
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final days = next.difference(today).inDays;
    return switch (days) {
      0 => 'Today',
      1 => 'Tomorrow',
      _ => 'In $days days',
    };
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.colors,
    required this.onTap,
  });

  final BillsCategory category;
  final AzamanColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final reachable = category.billerCount > 0;
    return BillsCard(
      onTap: onTap,
      semanticLabel: reachable
          ? '${category.label}, ${category.billerCount} billers'
          : '${category.label}, not available yet',
      child: Row(
        children: [
          Expanded(
            child: Text(
              category.label,
              style: AzText.body.copyWith(
                color: reachable ? colors.textPrimary : colors.textTertiary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            reachable ? '${category.billerCount}' : 'Soon',
            style: AzText.caption.copyWith(color: colors.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({
    required this.request,
    required this.colors,
    required this.onTap,
  });

  final BillPaymentRequest request;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final who = request.isIncoming
        ? '${request.counterpartyName} asked you'
        : 'You asked ${request.counterpartyName}';
    return BillsCard(
      onTap: onTap,
      semanticLabel:
          '$who to pay ${request.displayName}, '
          '${_requestStateLabel(request.state)}',
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  request.displayName,
                  style: AzText.body.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '$who · ${request.identifierMasked}',
                  style: AzText.caption.copyWith(color: colors.textTertiary),
                ),
              ],
            ),
          ),
          Text(
            _requestStateLabel(request.state),
            style: AzText.caption.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

String _requestStateLabel(BillRequestState state) {
  switch (state) {
    case BillRequestState.pending:
      return 'Waiting';
    case BillRequestState.acceptedAwaitingPayment:
      return 'Sent to pay';
    case BillRequestState.paid:
      return 'Paid';
    case BillRequestState.failed:
      return 'Failed';
    case BillRequestState.declined:
      return 'Declined';
    case BillRequestState.cancelled:
      return 'Cancelled';
    case BillRequestState.expired:
      return 'Expired';
  }
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({required this.receipt, required this.colors});

  final BillPaymentReceipt receipt;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    // Only a provider-completed payment is called paid; anything else states
    // what it is, in its own words.
    final label = switch (receipt.state) {
      BillPaymentState.paid => 'Paid',
      BillPaymentState.pending => 'Pending',
      BillPaymentState.processing => 'Processing',
      BillPaymentState.failed => 'Failed',
      BillPaymentState.unknown => 'Unconfirmed',
    };
    return BillsCard(
      semanticLabel:
          '${receipt.billerName}, $label, '
          '${receipt.totalAmount.toStringAsFixed(2)} ${receipt.currency}',
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  receipt.billerName,
                  style: AzText.body.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  receipt.reference ?? receipt.identifierMasked,
                  style: AzText.caption.copyWith(color: colors.textTertiary),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${receipt.totalAmount.toStringAsFixed(2)} ${receipt.currency}',
                style: AzText.bodyS.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: AzText.caption.copyWith(
                  color: receipt.state == BillPaymentState.failed
                      ? colors.danger
                      : colors.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.colors});

  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: colors.mutedAccent,
          ),
        ),
      ),
    );
  }
}

const _kMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Saved bills that have a member-set reminder day, with the date it next
/// falls on, soonest first. Bills without a reminder are not listed: nothing
/// is guessed about when they are due.
List<(SavedBillAccount, DateTime)> billsComingUp(
  List<SavedBillAccount> accounts,
  DateTime now,
) {
  final out = <(SavedBillAccount, DateTime)>[];
  for (final a in accounts) {
    final day = a.reminderDayOfMonth;
    if (day == null || day < 1 || day > 31) continue;
    out.add((a, billReminderCycle(day, now).next));
  }
  out.sort((x, y) => x.$2.compareTo(y.$2));
  return out;
}

class _ComingUpRow extends StatelessWidget {
  const _ComingUpRow({
    required this.tone,
    required this.account,
    required this.next,
    required this.onTap,
  });

  final AzTwoTone tone;
  final SavedBillAccount account;
  final DateTime next;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lower.textPrimary;
    final date = '${next.day} ${_kMonths[next.month - 1]}';
    return Semantics(
      button: true,
      label: '${account.displayName}, monthly, next on $date',
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: ShapeDecoration(
            color: tone.lowerCard,
            shape: activitySquircle(18),
          ),
          child: Row(
            children: [
              NameFace(name: account.billerName, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.body.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Monthly, next on $date',
                      style: AzText.caption.copyWith(
                        color: tone.lowerSecondaryInk,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                HugeIconsStroke.arrowRight01,
                size: 16,
                color: tone.lowerSecondaryInk,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
