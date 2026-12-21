part of 'external_payments_screen.dart';

class _ReceivingDetails extends StatefulWidget {
  const _ReceivingDetails({required this.api});
  final ExternalPaymentsApi api;

  @override
  State<_ReceivingDetails> createState() => _ReceivingDetailsState();
}

class _ReceivingDetailsState extends State<_ReceivingDetails> {
  late Future<ReceivingMethod?> _method = widget.api.method();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _method,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.done &&
          !snapshot.hasError) {
        return _PaymentForm(
          api: widget.api,
          mode: 'METHOD',
          method: snapshot.data,
        );
      }
      return AzTwoToneFrame(
        title: 'Receiving details',
        upper: (context, tone) => const SizedBox.shrink(),
        lower: (context, tone) => _paymentContent([
          if (snapshot.hasError) ...[
            _PaymentError(
              _paymentError(snapshot.error!, 'load receiving details'),
            ),
            OutlinedButton(
              onPressed: () => setState(() => _method = widget.api.method()),
              child: const Text('Retry'),
            ),
          ] else
            const Center(child: CircularProgressIndicator()),
        ]),
      );
    },
  );
}

const _disputeReasons = {
  'NOT_RECEIVED': 'Payment not received',
  'LESS': 'Received less than the record amount',
  'MORE': 'Received more than the record amount',
  'OTHER': 'Other issue',
};

class _PaymentForm extends StatefulWidget {
  const _PaymentForm({
    required this.api,
    required this.mode,
    this.friendshipId,
    this.friendName,
    this.method,
    this.record,
  });

  final ExternalPaymentsApi api;
  final String mode;
  final String? friendshipId;
  final String? friendName;
  final ReceivingMethod? method;
  final ExternalPayment? record;

  @override
  State<_PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<_PaymentForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _sender = TextEditingController();
  final _reference = TextEditingController();
  late final _provider = TextEditingController(text: widget.method?.provider);
  late final _accountName = TextEditingController(
    text: widget.method?.accountName,
  );
  late final _accountNumber = TextEditingController(
    text: widget.method?.accountNumber,
  );
  late String _channel = widget.method?.channel == 'BANK' ? 'BANK' : 'MOMO';
  late String? _friendshipId = widget.friendshipId;
  Future<List<SendRecipient>>? _friends;
  String _reason = 'NOT_RECEIVED';
  final _requestIds = <(String, String, String), String>{};
  Uint8List? _receipt;
  DateTime? _paidAt;
  String? _receiptError;
  String? _error;
  bool _methodRequired = false;
  bool _busy = false;
  bool _picking = false;

  bool get _compose => widget.mode == 'SEND' || widget.mode == 'REQUEST';
  bool get _differentAmount => _reason == 'LESS' || _reason == 'MORE';

  @override
  void initState() {
    super.initState();
    if (_compose && widget.friendshipId == null) {
      _friends = widget.api.friends();
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _sender.dispose();
    _reference.dispose();
    _provider.dispose();
    _accountName.dispose();
    _accountNumber.dispose();
    super.dispose();
  }

  Future<void> _pickReceipt([ImageSource source = ImageSource.gallery]) async {
    if (_picking || _busy) return;
    setState(() {
      _picking = true;
      _receiptError = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: source == ImageSource.camera ? 2000 : null,
        imageQuality: source == ImageSource.camera ? 88 : null,
      );
      if (!mounted || file == null) return;
      if (await file.length() > receiptByteLimit) {
        throw const FormatException();
      }
      final bytes = await file.readAsBytes();
      if (receiptSubtype(bytes) == null) throw const FormatException();
      if (mounted) setState(() => _receipt = bytes);
    } on FormatException {
      if (mounted) {
        setState(() {
          _receipt = null;
          _receiptError = 'Choose a JPEG or PNG up to 3 MiB.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _receiptError = 'Couldn’t open the image picker. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _pickPaidAt() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _paidAt ?? now,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_paidAt ?? now),
    );
    if (!mounted || time == null) return;
    setState(
      () => _paidAt = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      ),
    );
  }

  String? _validateAmount(String? value) {
    final amount = _normalizeAmount(value ?? '');
    if (amount == null) {
      return 'Enter a positive cedi amount with up to two decimal places.';
    }
    final record = widget.record;
    if (widget.mode == 'CONFIRM' &&
        (amount != record!.amount || amount != record.proof?['amount'])) {
      return 'The amounts differ. Go back and report an issue.';
    }
    if (widget.mode == 'DISPUTE' && _differentAmount) {
      final expected = BigInt.parse(record!.amount.replaceAll('.', ''));
      final reported = BigInt.parse(amount.replaceAll('.', ''));
      if (_reason == 'LESS' ? reported >= expected : reported <= expected) {
        return 'Enter the actual amount received for the selected reason.';
      }
    }
    return null;
  }

  Future<void> _stopSharing() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop sharing receiving details?'),
        content: const Text(
          'Friends will no longer see these details on open records. Existing receipts and reviews stay available.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Stop sharing'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.removeMethod();
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _paymentError(error, 'remove receiving details');
        });
      }
    }
  }

  Future<void> _submit() async {
    if (_busy || _picking || !_form.currentState!.validate()) return;
    final mode = widget.mode;
    if (_compose && _friendshipId == null) return;
    if (mode == 'PROOF' &&
        (_receipt == null ||
            _paidAt == null ||
            _paidAt!.isAfter(DateTime.now()))) {
      setState(
        () => _error = _receipt == null
            ? 'Choose a receipt image.'
            : 'Enter the date and time you paid, up to the current time.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _methodRequired = false;
    });

    final amount = _normalizeAmount(_amount.text);
    final description = _description.text.trim();
    final record = widget.record;
    try {
      final Object result;
      switch (mode) {
        case 'METHOD':
          result = await widget.api.saveMethod(
            ReceivingMethod(
              channel: _channel,
              provider: _provider.text.trim(),
              accountName: _accountName.text.trim(),
              accountNumber: _accountNumber.text.trim(),
            ),
          );
        case 'PROOF':
          result = await widget.api.uploadProof(
            record!,
            receipt: _receipt!,
            amount: amount!,
            sender: _sender.text.trim(),
            reference: _reference.text.trim(),
            paidAt: _paidAt!,
          );
        case 'CONFIRM':
          result = await widget.api.confirm(record!, amount!);
        case 'DISPUTE':
          result = await widget.api.dispute(
            record!,
            reason: _reason,
            received: amount,
            note: description,
          );
        default:
          final friend = _friendshipId!;
          final id = _requestIds.putIfAbsent((
            friend,
            amount!,
            description,
          ), () => const Uuid().v4());
          result = await widget.api.create(
            friendshipId: friend,
            kind: mode,
            amount: amount,
            description: description,
            clientRequestId: id,
          );
      }
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _methodRequired =
            error is ApiException && error.code == 'METHOD_REQUIRED';
        _error = _methodRequired && mode == 'REQUEST'
            ? 'Add your receiving details before requesting a payment.'
            : _paymentError(error, 'save your changes');
        if (record != null &&
            error is ApiException &&
            error.statusCode == 409) {
          _error =
              'This record may have changed. Go back to see the latest status.';
        }
        _busy = false;
      });
    }
  }

  Widget _text(
    String label,
    TextEditingController controller, {
    TextInputType? keyboard,
    String? Function(String?)? validator,
    int maxLines = 1,
    String? prefix,
    TextInputAction? action,
    void Function(String)? onSubmitted,
  }) => TextFormField(
    controller: controller,
    enabled: !_busy,
    decoration: InputDecoration(labelText: label, prefixText: prefix),
    keyboardType: keyboard,
    maxLines: maxLines,
    // Single-line fields advance with the keyboard's Next key so the next
    // input scrolls into view without hunting under the keyboard on small
    // phones; a multi-line field keeps the return key for new lines.
    textInputAction:
        action ??
        (maxLines > 1 ? TextInputAction.newline : TextInputAction.next),
    onFieldSubmitted: onSubmitted,
    validator:
        validator ??
        (value) => value == null || value.trim().isEmpty
            ? 'Enter ${label.toLowerCase()}.'
            : null,
  );

  Widget _amountField(
    String label, {
    TextInputAction? action,
    void Function(String)? onSubmitted,
  }) => _text(
    label,
    _amount,
    keyboard: const TextInputType.numberWithOptions(decimal: true),
    validator: _validateAmount,
    prefix: 'GH₵ ',
    action: action,
    onSubmitted: onSubmitted,
  );

  /// A clean, left-aligned selector row (date, receipt): a leading icon, the
  /// label filling the width, squircle shape, 52dp target. Reads as a form
  /// input rather than a centred button.
  Widget _pickerButton({
    required IconData icon,
    required String text,
    required VoidCallback? onPressed,
  }) => OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
    ),
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 12),
        Expanded(child: Text(text, textAlign: TextAlign.left)),
      ],
    ),
  );

  Widget _choice(
    String label,
    Map<String, String> options,
    String? value,
    ValueChanged<String> change,
  ) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    itemHeight: 48,
    borderRadius: BorderRadius.circular(18),
    icon: const Icon(HugeIconsStroke.arrowDown01, size: 18),
    decoration: InputDecoration(labelText: label),
    validator: (choice) =>
        choice == null ? 'Choose ${label.toLowerCase()}.' : null,
    items: [
      for (final entry in options.entries)
        DropdownMenuItem(
          value: entry.key,
          child: Text(entry.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: _busy
        ? null
        : (value) {
            if (value != null) setState(() => change(value));
          },
  );

  Widget _friendPicker() {
    if (_friends == null) return Text('Friend · ${widget.friendName ?? '—'}');
    return FutureBuilder(
      future: _friends,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PaymentError(_paymentError(snapshot.error!, 'load friends')),
              TextButton(
                onPressed: () =>
                    setState(() => _friends = widget.api.friends()),
                child: const Text('Retry'),
              ),
            ],
          );
        }
        final friends = snapshot.requireData;
        if (friends.isEmpty) {
          return const Text('Add a friend before creating a payment record.');
        }
        return _choice(
          'Friend',
          {for (final friend in friends) friend.friendshipId!: friend.name},
          _friendshipId,
          (value) => _friendshipId = value,
        );
      },
    );
  }

  (String, String, String) get _copy => switch (widget.mode) {
    'METHOD' => (
      'Receiving details',
      'Any accepted friend who starts a payment to you can see this account name and number. Only save details you want to share.',
      'Save receiving details',
    ),
    'PROOF' => (
      'Upload receipt',
      widget.api.shop
          ? 'Pay externally first. The store owner or an authorised reviewer at this outlet will check your receipt.'
          : 'Add your receipt after your provider confirms the payment. Only you and the recipient can view it in Azaman.',
      'Submit receipt',
    ),
    'CONFIRM' => (
      'Confirm receipt of payment',
      'Check your own MoMo or bank account and enter the amount that arrived.',
      'Confirm payment received',
    ),
    'DISPUTE' => (
      'Report an issue',
      'Check your own MoMo or bank account before submitting your review.',
      'Submit dispute',
    ),
    'REQUEST' => (
      'Request a payment',
      'Your friend can use your receiving details to pay through their provider.',
      'Create payment request',
    ),
    _ => (
      'Record a payment',
      'Create a record, then use the recipient’s receiving details to pay through your provider.',
      'Create payment record',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (title, instruction, submit) = _copy;
    final mode = widget.mode;
    return PopScope(
      canPop: !_busy,
      child: AzTwoToneFrame(
        title: title,
        pinUpper: true,
        showBack: true,
        onBack: _busy ? () {} : () => Navigator.of(context).maybePop(),
        upper: (context, tone) => _paymentContent([Text(instruction)]),
        lower: (context, tone) => Form(
          key: _form,
          child: _paymentContent([
            if (_compose) ...[
              _friendPicker(),
              _amountField('Amount'),
              _text('Description', _description, maxLines: 2),
            ],
            if (mode == 'METHOD') ...[
              _choice(
                'Receiving method',
                const {'MOMO': 'Mobile money', 'BANK': 'Bank transfer'},
                _channel,
                (value) => _channel = value,
              ),
              _text(
                _channel == 'BANK' ? 'Bank name' : 'MoMo provider',
                _provider,
              ),
              _text('Account name', _accountName),
              _text(
                _channel == 'BANK' ? 'Account number' : 'Mobile money number',
                _accountNumber,
                keyboard: TextInputType.phone,
              ),
              if (widget.method != null)
                TextButton(
                  onPressed: _busy ? null : _stopSharing,
                  child: const Text('Remove receiving details'),
                ),
            ],
            if (mode == 'PROOF') ...[
              _amountField('Amount paid'),
              _text('Sender name', _sender),
              _text('Transaction reference', _reference),
              _pickerButton(
                icon: HugeIconsStroke.calendar03,
                text: _paidAt == null
                    ? 'Choose payment date and time'
                    : _localDate(context, _paidAt),
                onPressed: _busy ? null : _pickPaidAt,
              ),
              _pickerButton(
                icon: HugeIconsStroke.camera01,
                text: 'Photograph receipt',
                onPressed: _busy || _picking
                    ? null
                    : () => _pickReceipt(ImageSource.camera),
              ),
              _pickerButton(
                icon: _receipt == null
                    ? HugeIconsStroke.imageUpload
                    : HugeIconsStroke.image01,
                text: _picking
                    ? 'Opening photos…'
                    : _receipt == null
                    ? 'Choose receipt image'
                    : 'Replace selected receipt',
                onPressed: _busy || _picking ? null : _pickReceipt,
              ),
              if (_receipt != null) ...[
                const Text('Receipt selected'),
                Image.memory(
                  _receipt!,
                  height: 132,
                  fit: BoxFit.contain,
                  cacheHeight: 396,
                  semanticLabel: 'Receipt preview',
                  errorBuilder: (_, __, ___) => const Text(
                    'Cannot display receipt. Choose another image.',
                  ),
                ),
                TextButton(
                  onPressed: _busy || _picking
                      ? null
                      : () => setState(() => _receipt = null),
                  child: const Text('Remove receipt'),
                ),
              ],
              const Text('JPEG or PNG up to 3 MiB.'),
              if (_receiptError != null) _PaymentError(_receiptError!),
            ],
            if (mode == 'DISPUTE') ...[
              _choice(
                'Reason',
                _disputeReasons,
                _reason,
                (value) => _reason = value,
              ),
              if (_reason == 'OTHER')
                _text('What happened', _description, maxLines: 3),
            ],
            if (mode == 'CONFIRM' || (mode == 'DISPUTE' && _differentAmount))
              // Only the explicit review button submits a receipt decision.
              _amountField(
                'Amount received',
                action: TextInputAction.done,
                onSubmitted: (_) => FocusScope.of(context).unfocus(),
              ),
            if (_error != null) _PaymentError(_error!),
            if (_methodRequired && mode == 'REQUEST')
              OutlinedButton(
                onPressed: () => _openPaymentPage<ReceivingMethod>(
                  context,
                  _ReceivingDetails(api: widget.api),
                ),
                child: const Text('Add receiving details'),
              ),
            FilledButton(
              onPressed:
                  _busy || _picking || (_compose && _friendshipId == null)
                  ? null
                  : _submit,
              child: Text(_busy ? 'Submitting…' : submit),
            ),
          ]),
        ),
      ),
    );
  }
}

String? _normalizeAmount(String input) {
  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(input.trim());
  if (match == null) return null;
  final cedis = BigInt.parse(match[1]!);
  final pesewas = (match[2] ?? '').padRight(2, '0');
  if (cedis == BigInt.zero && pesewas == '00') return null;
  return '$cedis.$pesewas';
}
