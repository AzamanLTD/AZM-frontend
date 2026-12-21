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
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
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

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final record = await widget.api.detail(widget.id);
      if (mounted) setState(() => _record = record);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ShopPaymentPending
              ? 'Waiting for the store to confirm the final amount and provide approved receiving details. Do not pay yet.'
              : _paymentError(error, 'load this payment record'),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit(String mode) async {
    final result = await _openPaymentPage<ExternalPayment>(
      context,
      _PaymentForm(api: widget.api, mode: mode, record: _record!),
    );
    if (!mounted) return;
    if (result != null) setState(() => _record = result);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final record = _loading || _error != null ? null : _record;
    return AzTwoToneFrame(
      title: 'Payment record',
      onRefresh: _load,
      upper: (context, tone) => _paymentContent([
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
        if (_loading && record == null)
          const Center(child: CircularProgressIndicator()),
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
                OutlinedButton(
                  onPressed: () => _openPaymentPage<void>(
                    context,
                    _PrivateReceipt(api: widget.api, id: record.id),
                  ),
                  child: const Text('View private receipt'),
                ),
              ],
            ),
          if (record.canReview) ...[
            const Text(
              'Check the amount that reached your MoMo or bank account before reviewing this payment.',
            ),
            FilledButton(
              onPressed: _loading || _error != null
                  ? null
                  : () => _edit('CONFIRM'),
              child: const Text('Confirm amount received'),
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
    Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    SelectableText(value?.toString() ?? '—'),
  ],
);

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
        Text(title, style: Theme.of(context).textTheme.titleMedium),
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
      if (_loading) const Center(child: CircularProgressIndicator()),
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
