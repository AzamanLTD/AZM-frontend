part of 'external_payments_screen.dart';

class _PaymentDetail extends StatefulWidget {
  const _PaymentDetail({required this.api, required this.id});
  final ExternalPaymentsApi api;
  final String id;

  @override
  State<_PaymentDetail> createState() => _PaymentDetailState();
}

class _PaymentDetailState extends State<_PaymentDetail>
    with WidgetsBindingObserver {
  ExternalPayment? _record;
  ShopQuote? _quote;
  // Preserve the reviewed terms across a lost acknowledgement and further
  // read failures. Only a server read can resolve an interrupted decision.
  ({ShopQuote quote, String decision, bool confirmed})? _attempt;
  bool _confirming = false;
  Timer? _expiry;
  bool _deciding = false;
  int _submitted = 0;
  String? _error;
  bool _loading = false;

  void _watchExpiry(ShopQuote quote) {
    if (quote.status != 'SENT') return;
    final remaining = quote.expiresAt.difference(DateTime.now());
    // The server normally grants 24 hours. Keep the timer within the safe
    // browser range even on a device whose clock is far behind.
    if (remaining > const Duration(days: 24)) return;
    _expiry = Timer(remaining, () {
      if (mounted && _quote == quote && !_deciding) _expire();
    });
  }

  void _expire() {
    _expiry?.cancel();
    setState(() {
      _quote = null;
      _error = 'Quote expired. Refresh to check for a new offer.';
    });
  }

  bool _canDecide(ShopQuote quote) {
    if (!mounted || _loading || _deciding || _quote != quote) return false;
    if (quote.isOpen) return true;
    _expire();
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    _expiry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      _load();
    }
  }

  bool _reconcile(ShopQuote current, {required bool recovering}) {
    final prior = _attempt;
    if (prior != null) {
      final reviewed = prior.quote;
      if (current.orderId != reviewed.orderId ||
          current.reference != reviewed.reference ||
          current.version < reviewed.version) {
        return false;
      }
      if (current.version == reviewed.version) {
        if (!reviewed.sameTerms(current)) return false;
        if (prior.confirmed && current.status != prior.decision) return false;
        if (current.status == 'SENT') {
          // A racing read may still see the old offer. Require a deliberate
          // refresh before offering another confirmation, never resend here.
          if (recovering || prior.decision == 'STALE') return false;
        }
      } else if (prior.confirmed && prior.decision == 'ACCEPTED') {
        return false;
      }
    }
    _attempt = switch (current.status) {
      'ACCEPTED' ||
      'DECLINED' ||
      'EXPIRED' => (quote: current, decision: current.status, confirmed: true),
      _ => null,
    };
    return true;
  }

  Future<void> _load({bool recovering = false}) async {
    if (_loading || _deciding) return;
    _expiry?.cancel();
    setState(() {
      _loading = true;
      _quote = null;
      if (widget.api.shop) _record = null;
      _error = null;
    });
    try {
      final record = await widget.api.detail(widget.id);
      // Do not reveal receiving details for a different price or order
      // after the customer has explicitly approved the displayed offer.
      final prior = _attempt;
      if (prior != null) {
        if (prior.decision != 'ACCEPTED' ||
            !prior.quote.matchesPayment(record)) {
          throw const FormatException(
            'Unexpected payment after quote decision',
          );
        }
        _attempt = (quote: prior.quote, decision: 'ACCEPTED', confirmed: true);
      }
      if (mounted) {
        setState(() {
          if (_record != null && _record!.status != record.status) _submitted++;
          _record = record;
        });
      }
    } on ShopPaymentPending catch (pending) {
      if (mounted) {
        setState(() {
          final current = pending.quote;
          final priorVersion = _attempt?.quote.version;
          if (current != null && !_reconcile(current, recovering: recovering)) {
            _error = recovering
                ? 'Your decision is not confirmed. Check the order again before paying.'
                : 'The quote changed. Refresh before paying.';
            return;
          }
          // Re-open the price review at the heading when the merchant
          // replaces an offer while the buyer is down at the decision buttons.
          if (current != null &&
              priorVersion != null &&
              current.version > priorVersion) {
            _submitted++;
          }
          _quote = current;
          if (current != null) {
            _watchExpiry(current);
          } else {
            _error =
                'Waiting for the store to confirm the final amount and provide approved receiving details. Do not pay yet.';
          }
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _paymentError(error, 'load this payment record'),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _decide(ShopQuote quote, bool accept) async {
    if (_confirming || !_canDecide(quote)) return;
    _confirming = true;
    try {
      final confirm = await AzamanConfirmSheet.show(
        context,
        title: accept
            ? 'Accept quote ${quote.version}?'
            : 'Decline quote ${quote.version}?',
        message: accept
            ? 'Agree to GH\u20b5 ${quote.total} for ${quote.reference}. No money moves when you accept.'
            : 'This offer will close. You can still ask the shop for a new quote.',
        confirmLabel: accept ? 'Accept quote' : 'Decline offer',
        cancelLabel: 'Go back',
      );
      if (confirm != true || !mounted || !_canDecide(quote)) return;
      if (!await askBeforePaying(context, reason: 'Answer this quote')) return;
    } finally {
      _confirming = false;
    }
    if (!_canDecide(quote)) return;
    _expiry?.cancel();
    setState(() => _deciding = true);
    final decision = accept ? 'ACCEPTED' : 'DECLINED';
    var recovering = false;
    try {
      await widget.api.decideQuote(widget.id, quote, accept: accept);
      _attempt = (quote: quote, decision: decision, confirmed: true);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException &&
          error.statusCode >= 400 &&
          error.statusCode < 500 &&
          error.statusCode != 408) {
        final stale = error.statusCode == 409;
        if (stale) {
          _attempt = (quote: quote, decision: 'STALE', confirmed: false);
        }
        setState(() {
          _quote = null;
          _deciding = false;
          _error = stale
              ? 'This quote has changed or expired. Refresh before deciding.'
              : 'We could not confirm your decision. Refresh to check the order.';
        });
        return;
      }
      _attempt = (quote: quote, decision: decision, confirmed: false);
      recovering = true;
    }
    if (!mounted) return;
    setState(() => _deciding = false);
    await _load(recovering: recovering);
  }

  Future<void> _edit(String mode) async {
    final result = await _openPaymentPage<ExternalPayment>(
      context,
      _PaymentForm(api: widget.api, mode: mode, record: _record!),
    );
    if (!mounted) return;
    if (result != null) {
      // Return to the status header after a successful submission.
      setState(() {
        _record = result;
        _submitted++;
      });
    }
    await _load();
  }

  String _reviewer(ExternalPayment record) =>
      widget.api.shop ? 'the store' : record.otherName ?? 'the recipient';

  @override
  Widget build(BuildContext context) {
    final record = _loading || _error != null ? null : _record;
    return AzTwoToneFrame(
      key: ValueKey(_submitted),
      title: _quote == null ? 'Payment record' : 'Order quote',
      onRefresh: _load,
      upper: (context, tone) => _paymentContent([
        if (_quote case final quote?) ...[
          Text(quote.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text('${quote.reference}  \u00b7  Quote ${quote.version}'),
        ],
        if (record != null) ...[
          Text(
            'GH₵ ${record.amount}',
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(color: tone.upper.textPrimary),
          ),
          if (widget.api.shop && record.status == 'AWAITING_PROOF')
            const Text(
              'Pay the store directly through your bank or MoMo app. Azaman does not collect, hold or guarantee this payment.',
            )
          else if (!widget.api.shop)
            Text('${_paymentDirection(record)} ${record.otherName ?? '—'}'),
          Text(record.description),
          Text(_paymentStatus(record)),
        ],
      ]),
      lower: (context, tone) => _paymentContent([
        if (_quote case final quote?)
          _DetailCard(
            title: 'For this order only',
            children: [
              _QuotePrice('Original total', quote.original),
              _QuotePrice('You save', quote.discount),
              const Divider(),
              _QuotePrice('New total', quote.total, total: true),
              if (quote.status == 'SENT') ...[
                Text(
                  'Valid until ${MaterialLocalizations.of(context).formatShortDate(quote.expiresAt)} at ${TimeOfDay.fromDateTime(quote.expiresAt).format(context)}',
                ),
                const Text(
                  'Accepting sets the price. Pay outside Azaman only when approved receiving details appear.',
                ),
                if (_deciding) const LinearProgressIndicator(),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: tone.lower.textPrimary,
                    foregroundColor: tone.lowerCard,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: _deciding ? null : () => _decide(quote, true),
                  child: const Text('Accept updated quote'),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tone.lower.textPrimary,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: _deciding ? null : () => _decide(quote, false),
                  child: const Text('Decline quote'),
                ),
              ] else ...[
                Text(switch (quote.status) {
                  'DECLINED' =>
                    'Quote declined. Wait for a new offer before paying.',
                  'EXPIRED' => 'Quote expired. Ask the store for a new offer.',
                  'ACCEPTED' =>
                    'Price accepted. Wait for approved receiving details before paying.',
                  _ => 'The offer is no longer available. Do not pay.',
                }),
              ],
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: tone.lower.textPrimary,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: _deciding ? null : _load,
                child: const Text('Refresh order'),
              ),
            ],
          ),
        if (_loading && record == null) const AzLoadingRows(rows: 3),
        if (_error != null) ...[
          _PaymentError(_error!),
          OutlinedButton(onPressed: _load, child: const Text('Retry')),
        ],
        if (record != null) ...[
          if (record.status == 'AWAITING_PROOF') ...[
            if (record.isPayer) ...[
              if (record.destination case final method?)
                _DetailCard(
                  title: 'Receiving details',
                  children: [
                    Text(_channelName(method.channel)),
                    _detailLine('Provider', method.provider),
                    _detailLine('Account name', method.accountName),
                    _detailLine('Account number', method.accountNumber),
                    if (method.channel == 'MOMO' && !widget.api.shop)
                      CurrentMomoName(method: method, api: widget.api),
                  ],
                )
              else
                const Text(
                  'Receiving details are unavailable for this record. If you haven’t paid, ask the recipient for current details before paying.',
                ),
              Text(
                record.destination == null
                    ? 'If you already paid, submit your receipt.'
                    : 'Pay through your provider. Wait for their confirmation, then upload your receipt.',
              ),
              FilledButton(
                onPressed: _loading || _error != null
                    ? null
                    : () => _edit('PROOF'),
                child: const Text('Upload receipt'),
              ),
            ] else
              const Text('The payer needs to submit a receipt.'),
          ],
          if (record.isPayer && record.status == 'AWAITING_RECIPIENT') ...[
            Text(
              'Receipt sent. Waiting for ${_reviewer(record)} to check their account. This payment is not confirmed yet.',
            ),
            OutlinedButton(onPressed: _load, child: const Text('Check status')),
          ],
          if (record.isPayer && record.status == 'DISPUTED')
            Text(
              'This payment is not confirmed. Contact ${_reviewer(record)} to settle the issue below. Do not pay again until you agree.',
            ),
          if (record.proof case final proof?)
            _DetailCard(
              title: 'Payment evidence',
              children: [
                _detailLine('Reported amount', _cedis(proof['amount'])),
                _detailLine('Sender', proof['sender']),
                _detailLine('Transaction reference', proof['reference']),
                _detailLine(
                  'Paid at',
                  _localDate(
                    context,
                    DateTime.tryParse(proof['paidAt']?.toString() ?? ''),
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 52),
                  ),
                  icon: const Icon(HugeIconsStroke.image01),
                  onPressed: () => _openPaymentPage<void>(
                    context,
                    _PrivateReceipt(api: widget.api, id: record.id),
                  ),
                  label: const Text('View private receipt'),
                ),
              ],
            ),
          if (record.canReview) ...[
            const Text(
              'Check the amount that reached your MoMo or bank account before reviewing this payment.',
            ),
            if (record.canConfirm)
              FilledButton(
                onPressed: _loading || _error != null
                    ? null
                    : () => _edit('CONFIRM'),
                child: const Text('Confirm amount received'),
              )
            else
              Text(
                'The receipt reports ${_cedis(record.proof?['amount']) ?? '—'}, not GH₵ ${record.amount}, so it cannot be confirmed. Report what reached your account.',
              ),
            OutlinedButton(
              onPressed: _loading || _error != null
                  ? null
                  : () => _edit('DISPUTE'),
              child: const Text('Report an issue'),
            ),
          ],
          if (record.status == 'RECIPIENT_CONFIRMED')
            _detailLine('Amount confirmed', _cedis(record.received)),
          if (record.dispute case final dispute?)
            _DetailCard(
              title: 'Dispute',
              children: [
                _detailLine('Reason', _disputeReasons[dispute['reason']]),
                if (dispute['reason'] == 'LESS' || dispute['reason'] == 'MORE')
                  _detailLine(
                    'Amount reported received',
                    _cedis(dispute['received']),
                  ),
                if (dispute['reason'] == 'OTHER')
                  _detailLine('Explanation', dispute['note']),
              ],
            ),
          _detailLine('Created', _localDate(context, record.createdAt)),
          _detailLine('Updated', _localDate(context, record.updatedAt)),
        ],
      ]),
    );
  }
}

String? _cedis(Object? amount) => amount == null ? null : 'GH₵ $amount';

Widget _detailLine(String label, Object? value) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(
      label,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    ),
    const SizedBox(height: 2),
    SelectableText(
      value?.toString() ?? '—',
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  ],
);

class _QuotePrice extends StatelessWidget {
  const _QuotePrice(this.label, this.amount, {this.total = false});
  final String label;
  final String amount;
  final bool total;
  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.copyWith(
      fontWeight: total ? FontWeight.w800 : FontWeight.w500,
      fontSize: total ? 20 : 15,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      container: true,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(label, style: style),
          Text('GH\u20b5 $amount', style: style),
        ],
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AzFrameCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          children: [
            const Icon(HugeIconsStroke.invoice01, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const Divider(height: 1),
        ...children,
      ],
    ),
  );
}

class _PrivateReceipt extends StatefulWidget {
  const _PrivateReceipt({required this.api, required this.id});
  final ExternalPaymentsApi api;
  final String id;

  @override
  State<_PrivateReceipt> createState() => _PrivateReceiptState();
}

class _PrivateReceiptState extends State<_PrivateReceipt> {
  MemoryImage? _image;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bytes = await widget.api.receipt(widget.id);
      if (mounted) setState(() => _image = MemoryImage(bytes));
    } catch (error) {
      if (mounted) {
        setState(() => _error = _paymentError(error, 'open the receipt'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _image?.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AzTwoToneFrame(
    title: 'Private receipt',
    upper: (context, tone) => const SizedBox.shrink(),
    lower: (context, tone) => _paymentContent([
      if (_loading) const AzLoadingRows(rows: 3),
      if (_error != null) ...[
        _PaymentError(_error!),
        OutlinedButton(onPressed: _load, child: const Text('Retry')),
      ],
      if (_image case final image?)
        InteractiveViewer(
          child: Image(
            image: image,
            semanticLabel: 'Payment receipt',
            errorBuilder: (_, _, _) => const _PaymentError(
              'This receipt image couldn’t be displayed.',
            ),
          ),
        ),
    ]),
  );
}
