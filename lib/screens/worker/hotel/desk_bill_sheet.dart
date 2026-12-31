import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_stay/desk_bill.dart';
import 'package:azaman/business_stay/desk_data.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

Future<void> showDeskBill(BuildContext context, FrontDeskStay stay) async {
  final scope = ProviderScope.containerOf(context, listen: false);
  final service = scope.read(hotelStaffServiceProvider);
  final id = service.workplaceId;
  if (id == null ||
      scope.read(handsProvider(id)).asData?.value.can('hotel.folio.view') !=
          true) {
    return;
  }
  await AzamanSheet.showPanel<void>(
    context,
    initialFraction: 0.8,
    builder: (_, scroll) => UncontrolledProviderScope(
      container: scope,
      child: _DeskBillSheet(stay, service, scroll),
    ),
  );
}

class _DeskBillSheet extends ConsumerStatefulWidget {
  const _DeskBillSheet(this.stay, this.service, this.scroll);
  final FrontDeskStay stay;
  final HotelStaffService service;
  final ScrollController scroll;

  @override
  ConsumerState<_DeskBillSheet> createState() => _DeskBillSheetState();
}

class _DeskBillSheetState extends ConsumerState<_DeskBillSheet> {
  final _cash = TextEditingController();
  final _item = TextEditingController();
  final _price = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  bool _editingExtra = false;
  bool _reviewingExtra = false;
  String get _hotel => widget.service.workplaceId!;
  DeskBill? _shown;
  String? _error;
  bool _busy = false;
  late final String? _account;

  @override
  void initState() {
    super.initState();
    _account = ref.read(authProvider).user?.id;
    _load();
  }

  @override
  void dispose() {
    _cash.dispose();
    _item.dispose();
    _price.dispose();
    _quantity.dispose();
    super.dispose();
  }

  bool _allowed({bool settlement = false}) {
    final rights = ref.read(handsProvider(_hotel));
    final access = rights.asData?.value;
    return _account == ref.read(authProvider).user?.id &&
        !rights.isLoading &&
        !rights.hasError &&
        identical(ref.read(hotelStaffServiceProvider), widget.service) &&
        access != null &&
        access.can('hotel.folio.view') &&
        (!settlement || access.can('hotel.folio.settle'));
  }

  bool get _canPost =>
      ref.read(handsProvider(_hotel)).asData?.value.can('hotel.folio.post') ==
      true;

  Future<void> _open() async {
    final ok = await AzamanConfirmSheet.show(
      context,
      title: 'Open a bill for ${widget.stay.guest}?',
      message:
          '${widget.stay.roomLabel}. Any unpaid room charges will appear here after the deposit is deducted. No payment will be recorded.',
      confirmLabel: 'Open bill',
      confirmKey: const Key('desk-open-confirm'),
    );
    if (mounted && ok == true && ModalRoute.of(context)?.isCurrent == true) {
      await _load(open: true);
    }
  }

  Future<void> _load({bool open = false}) async {
    if (_busy ||
        !_allowed() ||
        (open && (!_canPost || _shown?.mayOpen != true))) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _shown = null;
      _resetExtra();
      _cash.clear();
    });
    try {
      final api = ref.read(deskApiProvider(_hotel));
      final bill = open
          ? await api.openBill(widget.stay)
          : await api.roomBill(widget.stay);
      if (mounted) setState(() => _shown = bill);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = staffSaid(e, 'The room bill could not be verified.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _resetExtra() {
    _editingExtra = false;
    _item.clear();
    _price.clear();
    _quantity.text = '1';
  }

  Future<void> _reviewExtra(DeskBill review, DeskExtra extra) async {
    bool current() =>
        mounted &&
        _allowed() &&
        _canPost &&
        identical(_shown, review) &&
        ModalRoute.of(context)?.isCurrent == true;
    if (_busy || _reviewingExtra || !current()) return;
    FocusScope.of(context).unfocus();
    _reviewingExtra = true;
    try {
      final ok = await AzamanConfirmSheet.show(
        context,
        title: 'Charge ${widget.stay.roomLabel}?',
        message:
            '${widget.stay.guest} · ${extra.name}\n'
            '${extra.quantity} × ${cedis(extra.unitGhs)} each\n'
            'Add ${cedis(extra.totalGhs)} before tax.\n\n'
            'This adds a charge to the guest’s bill. No payment is recorded.',
        confirmLabel: 'Add charge',
        confirmKey: const Key('desk-extra-confirm'),
      );
      if (ok != true || !current()) return;
      setState(() => _busy = true);
      try {
        final saved = await ref
            .read(deskApiProvider(_hotel))
            .postExtra(
              widget.stay,
              review,
              extra,
              key: const Uuid().v4(),
              stillAllowed: current,
            );
        if (mounted) {
          setState(() {
            _resetExtra();
            _shown = saved;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _shown = null;
            _resetExtra();
            _error =
                '${staffSaid(e, 'Charge not confirmed.')} '
                'Refresh the bill and check for ${extra.name} before adding it again.';
          });
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } finally {
      _reviewingExtra = false;
    }
  }

  Future<void> _review(DeskBill review, int cash) async {
    if (_busy || !_allowed(settlement: true)) return;
    final total = review.bill.total!;
    final change = cash - pesewasOf(total.ghs)!;
    FocusScope.of(context).unfocus();
    final ok = await AzamanConfirmSheet.show(
      context,
      title: 'Record cash for ${widget.stay.guest}?',
      message:
          '${widget.stay.roomLabel} · Bill ${total.label}\n'
          'Received ${cedis(fromPesewas(cash))}\n'
          'Give back ${cedis(fromPesewas(change))}.\n\n'
          'Confirm only after receiving the cash. Checkout is separate.',
      confirmLabel: 'Record cash',
      confirmKey: const Key('desk-cash-confirm'),
    );
    if (!mounted ||
        ok != true ||
        _busy ||
        !_allowed(settlement: true) ||
        !identical(_shown, review) ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    setState(() => _busy = true);
    try {
      final saved = await ref
          .read(deskApiProvider(_hotel))
          .recordCash(
            widget.stay,
            review,
            cash,
            const Uuid().v4(),
            stillAllowed: () =>
                mounted &&
                _allowed(settlement: true) &&
                identical(_shown, review) &&
                ModalRoute.of(context)?.isCurrent == true,
          );
      if (mounted) setState(() => _shown = saved);
    } catch (e) {
      // A lost reply may hide a successful close. Only a fresh read may
      // offer another payment. Never repeat the write on refresh.
      if (mounted) {
        setState(() {
          _shown = null;
          _error = staffSaid(
            e,
            'Payment not confirmed. Refresh to check the receipt before taking any more cash.',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authProvider.select((a) => a.user?.id));
    ref.watch(hotelStaffServiceProvider);
    ref.watch(handsProvider(_hotel));
    final review = _shown;
    final bill = review?.bill;
    final receipt = review?.payment;
    final extra = DeskExtra.parse(_item.text, _price.text, _quantity.text);
    final cash = deskCashPesewas(_cash.text);
    final enough =
        cash != null &&
        bill?.total != null &&
        cash >= pesewasOf(bill!.total!.ghs)!;
    return ListView(
      controller: widget.scroll,
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      children: [
        const Text('Room bill', style: AzText.title),
        if (!_allowed())
          const Text(
            'Your workplace or access changed. Open the front desk again.',
          )
        else ...[
          Text('${widget.stay.guest} · ${widget.stay.roomLabel}'),
          const SizedBox(height: 12),
          if (_error != null)
            Text(
              _error!,
              style: AzText.body.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          if (review != null && bill != null) ...[
            Text(switch (bill.status) {
              'NONE' =>
                bill.enabled
                    ? 'No room bill yet.'
                    : 'Room bills are switched off.',
              'FINALIZED' =>
                ref.watch(payDirectOnlyProvider)
                    ? 'Bill ready. Check the payment record with the guest.'
                    : 'Sent to the guest for payment.',
              'CLOSED' => 'Bill closed.',
              'PAID' => 'Bill settled.',
              _ => bill.lines.isEmpty ? 'No charges yet.' : 'Open bill',
            }, style: AzText.bodyL),
            if (review.mayOpen && _canPost)
              FilledButton(
                key: const Key('desk-open-bill'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
                onPressed: _busy ? null : _open,
                child: const Text('Open bill'),
              ),
            for (final item in bill.lines)
              _line(
                '${item.quantity} × ${item.name}',
                item.lineTotal?.label ?? '—',
                subtitle: item.postedByHotel ? 'Hotel' : item.orderedBy?.name,
              ),
            if (bill.lines.isNotEmpty) ...[
              const Divider(),
              if (bill.tax != null) ...[
                _line('Subtotal', bill.subtotal?.label ?? '—'),
                _line('Tax', bill.tax!.label),
              ],
              if (review.tip != null && review.tip != '0.00')
                _line('Tip', cedis(review.tip)),
              _line('Bill total', bill.total?.label ?? '—'),
            ],
            if (receipt != null) ...[
              const Divider(),
              const Text('Cash payment', style: AzText.title),
              if (receipt.paidAt != null)
                Text(DateFormat('d MMM yyyy, HH:mm').format(receipt.paidAt!)),
              _line('Payment', cedis(receipt.amount)),
              _line('Received', cedis(receipt.received)),
              _line('Change', cedis(receipt.change)),
              Text(receipt.description),
              if (receipt.id != null)
                Text('Receipt ${receipt.id}', style: AzText.bodyS),
            ] else if (bill.status == 'PAID')
              const Text('No verified cash record is available.'),
            if (review.mayPostExtra && _canPost)
              if (!_editingExtra)
                OutlinedButton(
                  key: const Key('desk-add-extra'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 52),
                  ),
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _cash.clear();
                          _editingExtra = true;
                        }),
                  child: const Text('Add room charge'),
                )
              else ...[
                const Divider(),
                TextField(
                  key: const Key('desk-extra-name'),
                  controller: _item,
                  enabled: !_busy,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Charge for',
                    hintText: 'Laundry, minibar…',
                    errorText: _item.text.trim().length > 200
                        ? 'Keep the description within 200 characters.'
                        : null,
                  ),
                ),
                TextField(
                  key: const Key('desk-extra-price'),
                  controller: _price,
                  enabled: !_busy,
                  textInputAction: TextInputAction.next,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Price each (GHS)',
                    errorText:
                        _price.text.isNotEmpty &&
                            (deskCashPesewas(_price.text) ?? 0) <= 0
                        ? 'Enter a positive price, like 12.50.'
                        : null,
                  ),
                ),
                TextField(
                  key: const Key('desk-extra-count'),
                  controller: _quantity,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Quantity (1–99)',
                  ),
                ),
                _line('Before tax', cedis(extra?.totalGhs)),
                FilledButton(
                  key: const Key('desk-extra-review'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 52),
                  ),
                  onPressed: _busy || extra == null
                      ? null
                      : () => _reviewExtra(review, extra),
                  child: const Text('Review charge'),
                ),
                TextButton(
                  key: const Key('desk-extra-cancel'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 52)),
                  onPressed: _busy ? null : () => setState(_resetExtra),
                  child: const Text('Cancel'),
                ),
              ],
            if (!_editingExtra &&
                review.mayTakeCash &&
                _allowed(settlement: true)) ...[
              const SizedBox(height: 16),
              TextField(
                key: const Key('desk-cash'),
                enabled: !_busy,
                controller: _cash,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Cash received (GHS)',
                  errorText: _cash.text.isEmpty || enough
                      ? null
                      : cash == null
                      ? 'Enter cedis and up to two decimal places.'
                      : 'Cash is short of the total.',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('desk-cash-review'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
                onPressed: _busy || !enough
                    ? null
                    : () => _review(review, cash),
                child: const Text('Review cash'),
              ),
            ],
          ],
          TextButton(
            key: const Key('desk-bill-refresh'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 52)),
            onPressed: _busy ? null : _load,
            child: Text(_busy ? 'Checking…' : 'Refresh bill'),
          ),
        ],
      ],
    );
  }

  Widget _line(String label, String amount, {String? subtitle}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AzText.body),
              if (subtitle != null) Text(subtitle, style: AzText.bodyS),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(amount, style: AzText.bodyL, textAlign: TextAlign.end),
        ),
      ],
    ),
  );
}
