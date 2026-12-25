// lib/pay_outside/check_receipt_page.dart
// =============================================================================
// The receipt the phone made from the customer's message, before it goes.
//
// The customer sees exactly what the shop will see, can put it right, and is
// told when the amount or the receiver does not fit the bill, or when a part
// is not in the picture. Then they add another picture, type the part, or send
// it as it is. None of that stops them: they know what they paid, and the shop
// checks its own account.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/pay_outside/how_to_pay_page.dart' show PaperNote;
import 'package:azaman/pay_outside/outside_payment.dart';
import 'package:azaman/pay_outside/payment_message.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';

class CheckReceiptPage extends StatefulWidget {
  const CheckReceiptPage({
    super.key,
    required this.bill,
    required this.read,
    required this.readFrom,
    required this.onSend,
    this.onMore,
    this.now = DateTime.now,
  });

  final OutsideBill bill;

  /// What the phone found. Null when the customer types it all.
  final PaymentMessage? read;
  final ReadFrom readFrom;

  /// Sends the receipt. Its error is shown here; on success the caller moves
  /// the customer on.
  final Future<void> Function(DetailsProof proof) onSend;

  /// Asks for another picture and answers with all of them read together, or
  /// null when none was chosen.
  final Future<PaymentMessage?> Function({required bool camera})? onMore;
  final DateTime Function() now;

  @override
  State<CheckReceiptPage> createState() => _CheckReceiptPageState();
}

class _CheckReceiptPageState extends State<CheckReceiptPage> {
  late PaymentMessage? _read = widget.read;
  late final _amount = TextEditingController(text: _read?.amount);
  late final _id = TextEditingController(text: _wholeId(_read));
  late final _name = TextEditingController(text: _read?.receiverName);
  late final _reference = TextEditingController(text: _read?.reference);
  late MomoNetwork? _network = _read?.network;
  late DateTime? _paidAt = _read?.paidAt;
  late bool _editing =
      _wireAmount == null || (_read == null && _wireId == null);
  bool _sending = false;
  bool _adding = false;
  String? _fault;

  @override
  void dispose() {
    _amount.dispose();
    _id.dispose();
    _name.dispose();
    _reference.dispose();
    super.dispose();
  }

  /// Half an ID would only mislead the shop.
  static String? _wholeId(PaymentMessage? read) =>
      read == null || read.transactionIdCut ? null : read.transactionId;

  /// `1,788` as `1788.00`, or null when it is not an amount.
  String? get _wireAmount {
    final m = RegExp(
      r'^(\d{1,8})(?:\.(\d{1,2}))?$',
    ).firstMatch(_amount.text.replaceAll(RegExp(r'[,\s]'), ''));
    if (m == null) return null;
    final cedis = int.parse(m[1]!);
    final pesewas = (m[2] ?? '').padRight(2, '0');
    if (cedis == 0 && pesewas == '00') return null;
    return '$cedis.$pesewas';
  }

  String? get _wireId {
    final id = _id.text.replaceAll(RegExp(r'\s'), '').toUpperCase();
    return RegExp(r'^[A-Z0-9.]{3,40}$').hasMatch(id) &&
            id.contains(RegExp(r'\d'))
        ? id
        : null;
  }

  DetailsProof? get _proof {
    final amount = _wireAmount, id = _wireId, read = _read;
    if (amount == null) return null;
    String? said(TextEditingController field) {
      final text = field.text.trim();
      return text.isEmpty ? null : text;
    }

    final name = said(_name), reference = said(_reference);
    return DetailsProof(
      amount: amount,
      transactionId: id,
      reference: reference,
      senderName: read?.senderName,
      senderNumber: read?.senderNumber,
      senderId: read?.senderId,
      receiverName: name,
      // The number belongs to the name that was read with it.
      receiverNumber: name == read?.receiverName ? read?.receiverNumber : null,
      network: _network,
      paidAt: _paidAt,
      readFrom: read == null ? ReadFrom.typed : widget.readFrom,
      typed: {
        if (read != null) ...{
          if (amount != read.amount) 'amount',
          if (id != null && id != _wholeId(read)) 'transactionId',
          if (reference != null && reference != read.reference) 'reference',
          if (name != null && name != read.receiverName) 'receiverName',
          if (_network != null && _network != read.network) 'network',
          if (_paidAt != null && _paidAt != read.paidAt) 'paidAt',
        },
      },
    );
  }

  /// What another picture might still show.
  List<PaymentPart> get _missing =>
      _read == null ? const [] : _proof?.missing ?? const [];

  /// Fills in what the new picture adds. What the customer typed stays.
  Future<void> _more({required bool camera}) async {
    if (_adding || _sending) return;
    setState(() {
      _adding = true;
      _fault = null;
    });
    final before = _missing;
    try {
      final read = await widget.onMore!(camera: camera);
      if (read == null || !mounted) return;
      final old = _read;
      void fill(TextEditingController field, String? was, String? now) {
        if (field.text.trim().isEmpty || field.text == (was ?? '')) {
          field.text = now ?? field.text;
        }
      }

      fill(_amount, old?.amount, read.amount);
      fill(_id, _wholeId(old), _wholeId(read));
      fill(_name, old?.receiverName, read.receiverName);
      fill(_reference, old?.reference, read.reference);
      _network ??= read.network;
      _paidAt ??= read.paidAt;
      _read = read;
      final left = _missing;
      if (left.isNotEmpty && left.length == before.length) {
        _fault =
            'That picture does not show ${_listed(left)} either. Try one of '
            'the end of the message.';
      }
    } catch (error) {
      _fault = plainError(
        error,
        fallback: 'The picture could not be read. Try another one.',
      );
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  static String _listed(List<PaymentPart> parts) {
    final words = [for (final part in parts) part.words];
    return words.length < 2
        ? words.join()
        : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
  }

  void _done() {
    FocusScope.of(context).unfocus();
    setState(() {
      if (_wireAmount == null) {
        _fault = 'Write the amount you sent, like 50.00.';
      } else if (_wireId == null &&
          (_read == null || _id.text.trim().isNotEmpty)) {
        _fault = 'Write the transaction ID from the message.';
      } else {
        _fault = null;
        _editing = false;
      }
    });
  }

  Future<void> _send() async {
    final proof = _proof;
    if (proof == null || _sending) return;
    AzamanHaptics.commit();
    setState(() {
      _sending = true;
      _fault = null;
    });
    try {
      await widget.onSend(proof);
    } catch (error) {
      if (mounted) {
        setState(
          () => _fault = plainError(
            error,
            fallback: 'It was not sent. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickTime() async {
    final now = widget.now();
    // Kept as Ghana's clock time, which is UTC.
    final start = _paidAt ?? now.toUtc();
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(start.year, start.month, start.day),
      firstDate: DateTime(now.year - 1),
      lastDate: now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: start.hour, minute: start.minute),
    );
    if (time == null || !mounted) return;
    setState(
      () => _paidAt = DateTime.utc(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    sending: _sending,
    sendingMessage: 'Still sending. Wait a moment for the answer.',
    child: AzPaperPage(
      title: _editing ? 'Your payment' : 'Check it',
      accent: widget.bill.shopAccent,
      builder: (context, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzPaper(
            tone: look.tone,
            child: _editing ? _form(look) : _receipt(look),
          ),
          if (_fault case final fault?)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  fault,
                  textAlign: TextAlign.center,
                  style: AzText.body.copyWith(
                    color: look.onGround,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 18),
          if (_editing)
            AzPaperButton(
              key: const ValueKey('receipt-done'),
              label: 'Done',
              icon: HugeIconsStroke.tick02,
              colour: look.onGround,
              solid: true,
              height: 54,
              onTap: _done,
            )
          else if (_missing.isNotEmpty)
            ..._missingChoices(look)
          else ...[
            AzPaperButton(
              key: const ValueKey('receipt-send'),
              label: 'Send to ${widget.bill.shopName}',
              icon: HugeIconsStroke.sent,
              colour: look.onGround,
              solid: true,
              height: 54,
              busy: _sending,
              onTap: _send,
            ),
            const SizedBox(height: 10),
            AzPaperButton(
              key: const ValueKey('receipt-change'),
              label: 'Change something',
              icon: HugeIconsStroke.edit02,
              colour: look.onGround,
              onTap: _sending ? null : () => setState(() => _editing = true),
            ),
          ],
        ],
      ),
    ),
  );

  /// Something is not in the picture: three ways on, the best one first.
  List<Widget> _missingChoices(AzPaperLook look) {
    final idle = !_sending && !_adding;
    return [
      if (widget.onMore != null) ...[
        AzPaperButton(
          key: const ValueKey('receipt-add-picture'),
          label: _adding ? 'Reading the picture' : 'Add another picture',
          icon: HugeIconsStroke.imageAdd01,
          colour: look.onGround,
          solid: true,
          height: 54,
          busy: _adding,
          onTap: _sending ? null : () => _more(camera: false),
        ),
        const SizedBox(height: 10),
        AzPaperButton(
          key: const ValueKey('receipt-add-photo'),
          label: 'Take a photo of the message',
          icon: HugeIconsStroke.camera01,
          colour: look.onGround,
          onTap: idle ? () => _more(camera: true) : null,
        ),
        const SizedBox(height: 10),
      ],
      AzPaperButton(
        key: const ValueKey('receipt-change'),
        label: 'Type what is missing',
        icon: HugeIconsStroke.edit02,
        colour: look.onGround,
        solid: widget.onMore == null,
        onTap: idle
            ? () => setState(() {
                _editing = true;
                _fault = null;
              })
            : null,
      ),
      const SizedBox(height: 10),
      AzPaperButton(
        key: const ValueKey('receipt-send'),
        label: 'Send it as it is',
        icon: HugeIconsStroke.sent,
        colour: look.onGround,
        busy: _sending,
        onTap: _adding ? null : _send,
      ),
    ];
  }

  // ── As the shop will see it ───────────────────────────────────────────────

  Widget _receipt(AzPaperLook look) {
    final tone = look.tone;
    final proof = _proof!;
    final soft = AzText.body.copyWith(color: tone.soft, height: 1.4);
    final billed = widget.bill.pesewas;
    final paid = int.parse(proof.amount.replaceAll('.', ''));
    final elsewhere =
        widget.bill.accounts.isNotEmpty &&
        widget.bill.accounts.every(
          (account) =>
              receiverAgrees(
                PaymentMessage(
                  kind: PaymentMessageKind.sent,
                  receiverName: proof.receiverName,
                  receiverNumber: proof.receiverNumber,
                ),
                name: account.name,
                number: account.number,
              ) ==
              false,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AzPaperTitle('Payment receipt', colour: look.print, size: 29),
        const SizedBox(height: 4),
        Text(switch (proof.readFrom) {
          ReadFrom.picture =>
            'Read from your screenshot. Check it before it goes.',
          ReadFrom.message =>
            'Read from your message. Check it before it goes.',
          ReadFrom.typed => 'Check it before it goes.',
        }, style: soft),
        const SizedBox(height: 14),
        MergeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: tone.ink),
                bottom: BorderSide(color: tone.ink),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(
                  'You sent',
                  style: AzText.body.copyWith(
                    color: tone.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  AzMoney.ghsExact(proof.amount) ?? '—',
                  style: TextStyle(
                    color: tone.ink,
                    fontSize: 25,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    fontFeatures: AzText.tabular,
                  ),
                ),
              ],
            ),
          ),
        ),
        _row(
          tone,
          'To',
          [
            proof.receiverName,
            proof.receiverNumber,
          ].whereType<String>().join('\n'),
        ),
        _row(tone, 'Transaction ID', proof.transactionId ?? ''),
        _row(tone, 'Reference', proof.reference ?? ''),
        if (proof.senderName != null || proof.senderNumber != null)
          _row(
            tone,
            'From',
            [proof.senderName, proof.senderNumber].nonNulls.join('\n'),
          ),
        _row(
          tone,
          'Network',
          [
            proof.network?.label,
            if (proof.senderId case final from?) 'Message from $from',
          ].nonNulls.join('\n'),
        ),
        _row(tone, 'Time', _time(proof.paidAt)),
        _row(tone, 'Bill', widget.bill.reference),
        if (_missing case final parts when parts.isNotEmpty) ...[
          const SizedBox(height: 14),
          PaperNote(
            key: const ValueKey('receipt-missing'),
            look: look,
            title: 'Some of it is missing',
            text:
                'Your ${proof.readFrom == ReadFrom.picture ? 'picture' : 'message'} '
                'does not show ${_listed(parts)}. '
                '${widget.bill.shopName} finds your payment sooner with '
                '${parts.length == 1 ? 'it' : 'them'}.',
          ),
        ],
        if (billed != null && paid != billed) ...[
          const SizedBox(height: 14),
          PaperNote(
            look: look,
            title: 'The bill is ${AzMoney.ghsExact(widget.bill.amount) ?? '—'}',
            text: paid < billed
                ? 'You sent less. The shop will ask for the rest.'
                : 'You sent more. Ask the shop about the difference.',
          ),
        ],
        if (elsewhere) ...[
          const SizedBox(height: 14),
          PaperNote(
            look: look,
            title: 'Another name on the payment',
            text:
                '${widget.bill.shopName} is paid on the account of '
                '${widget.bill.accounts.first.name}. Check that this is the '
                'right message.',
          ),
        ],
        if (_read != null) ...[
          const SizedBox(height: 14),
          PaperNote(
            key: const ValueKey('receipt-left-out'),
            look: look,
            title: 'Left out',
            text: 'Your balance and the rest of the message.',
          ),
        ],
      ],
    );
  }

  Widget _row(AzPaperTone tone, String label, String value) => MergeSemantics(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tone.rule)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(label, style: AzText.body.copyWith(color: tone.soft)),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: AzPaperValue(
              value.isEmpty ? '—' : value,
              align: TextAlign.right,
              style: AzText.body.copyWith(
                color: tone.ink,
                fontWeight: FontWeight.w600,
                fontFeatures: AzText.tabular,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  static const _months = [
    ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
    ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  ];

  static String _time(DateTime? t) => t == null
      ? ''
      : '${t.day} ${_months[t.month - 1]} ${t.year}, '
            '${t.hour.toString().padLeft(2, '0')}:'
            '${t.minute.toString().padLeft(2, '0')}';

  // ── Putting it right ──────────────────────────────────────────────────────

  Widget _form(AzPaperLook look) {
    final tone = look.tone;
    InputDecoration field(String label, {String? hint}) => InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: AzText.body.copyWith(color: tone.soft),
      hintStyle: AzText.body.copyWith(color: tone.soft),
      filled: true,
      fillColor: look.print.withValues(alpha: 0.07),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: look.print, width: 1.5),
      ),
    );
    final typed = AzText.bodyL.copyWith(color: tone.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AzPaperTitle('What you paid', colour: look.print),
        const SizedBox(height: 4),
        Text(
          'It is all in the message your network sent you.',
          style: AzText.body.copyWith(color: tone.soft, height: 1.4),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('receipt-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
            LengthLimitingTextInputFormatter(13),
          ],
          textInputAction: TextInputAction.next,
          style: typed,
          cursorColor: look.print,
          decoration: field('Amount in cedis', hint: widget.bill.amount),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('receipt-id'),
          controller: _id,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          inputFormatters: [LengthLimitingTextInputFormatter(48)],
          textInputAction: TextInputAction.next,
          style: typed,
          cursorColor: look.print,
          decoration: field('Transaction ID'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('receipt-reference'),
          controller: _reference,
          autocorrect: false,
          enableSuggestions: false,
          inputFormatters: [LengthLimitingTextInputFormatter(60)],
          textInputAction: TextInputAction.next,
          style: typed,
          cursorColor: look.print,
          decoration: field('Reference you wrote, if any'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('receipt-name'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(80)],
          style: typed,
          cursorColor: look.print,
          decoration: field('Name it went to'),
        ),
        const SizedBox(height: 14),
        Text('Network', style: AzText.bodyS.copyWith(color: tone.soft)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final network in MomoNetwork.values)
              Semantics(
                selected: _network == network,
                inMutuallyExclusiveGroup: true,
                child: AzPaperButton(
                  label: network.label,
                  icon: _network == network
                      ? HugeIconsStroke.tick02
                      : HugeIconsStroke.smartPhone01,
                  colour: look.print,
                  solid: _network == network,
                  onTap: () => setState(
                    () => _network = _network == network ? null : network,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        AzPaperButton(
          key: const ValueKey('receipt-time'),
          label: _paidAt == null ? 'Add the time' : _time(_paidAt),
          icon: HugeIconsStroke.clock01,
          colour: look.print,
          onTap: _pickTime,
        ),
      ],
    );
  }
}
