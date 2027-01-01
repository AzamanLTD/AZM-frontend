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
            const AzLoadingRows(),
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
    this.method,
    this.record,
  });

  final ExternalPaymentsApi api;
  final String mode;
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
  MomoMatch? _match;
  late String _channel = widget.method?.channel == 'BANK' ? 'BANK' : 'MOMO';
  String _reason = 'NOT_RECEIVED';
  Uint8List? _receipt;
  DateTime? _paidAt;
  String? _receiptError;
  String? _error;
  bool _busy = false;
  bool _picking = false;
  bool _checkedAccount = false;

  bool get _differentAmount => _reason == 'LESS' || _reason == 'MORE';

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
    final confirmed = await AzamanConfirmSheet.show(
      context,
      title: 'Stop sharing receiving details?',
      message:
          'Friends will no longer see these details on open records. Existing receipts and reviews stay available.',
      confirmLabel: 'Stop sharing',
      cancelLabel: 'Cancel',
    );
    if (!mounted || confirmed != true || _busy) return;
    await _changeMethod(null);
  }

  // Confirm the exact details on the same server request that writes them.
  Future<void> _changeMethod(ReceivingMethod? method) async {
    if (_busy) return;
    final scope = ProviderScope.containerOf(context, listen: false);
    final member = scope.read(authProvider).user?.id;
    bool current() => mounted && scope.read(authProvider).user?.id == member;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final methods = await widget.api.signInMethods();
      if (!mounted || !current()) return;
      ReceivingMethod? saved;
      final ok = await proveOwner(
        context,
        methods: methods,
        title: 'Confirm it is you',
        actionLabel: method == null ? 'Remove' : 'Save',
        notProved: 'Your identity could not be confirmed.',
        send: (proof) async {
          if (!current()) throw StateError('Account changed');
          if (method == null) {
            await widget.api.removeMethod(proof);
          } else {
            saved = await widget.api.saveMethod(method, proof);
          }
        },
      );
      if (mounted && ok && current()) Navigator.of(context).pop(saved);
    } catch (error) {
      if (current()) {
        setState(
          () => _error = _paymentError(error, 'change receiving details'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _proved() => askBeforePaying(
    context,
    reason: switch (widget.mode) {
      'PROOF' => 'Say you have paid',
      'CONFIRM' => 'Say the money arrived',
      'DISPUTE' => 'Report this payment',
      _ => 'Save this payment record',
    },
  );

  Future<void> _submit() async {
    if (_busy || _picking || !_form.currentState!.validate()) return;
    final mode = widget.mode;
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
    if (mode == 'CONFIRM' && !_checkedAccount) {
      setState(
        () => _error =
            'Check your account, then tick the box to say the money arrived.',
      );
      return;
    }
    if (mode == 'METHOD') {
      final mobile = _channel == 'MOMO';
      if (mobile && _match == null) {
        setState(
          () => _error =
              'Enter a Ghana mobile number and select its network to confirm the registered name.',
        );
        return;
      }
      return _changeMethod(
        ReceivingMethod(
          channel: _channel,
          provider: mobile ? _match!.network : _provider.text.trim(),
          accountName: mobile ? _match!.name : _accountName.text.trim(),
          accountNumber: mobile ? _match!.number : _accountNumber.text.trim(),
        ),
      );
    }
    if (!await _proved() || !mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    final amount = _normalizeAmount(_amount.text);
    final description = _description.text.trim();
    final record = widget.record;
    try {
      final Object result;
      switch (mode) {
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
          result = await widget.api.confirm(
            record!,
            amount!,
            checkedExternally: _checkedAccount,
          );
        case 'DISPUTE':
          result = await widget.api.dispute(
            record!,
            reason: _reason,
            received: amount,
            note: description,
          );
        default:
          throw StateError('Unknown payment form: $mode');
      }
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _paymentError(error, 'save your changes');
        if (record != null &&
            error is ApiException &&
            error.statusCode == 409) {
          _error =
              'This record may have changed. Go back to see the latest status.';
        } else if (record != null &&
            (error is! ApiException || error.statusCode >= 500)) {
          // The server may have saved it before the answer was lost.
          _error =
              'We could not confirm this was saved. Go back and check the status before trying again.';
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
    _ => throw StateError('Unknown payment form: ${widget.mode}'),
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
            if (mode == 'METHOD') ...[
              _choice(
                'Receiving method',
                const {'MOMO': 'Mobile money', 'BANK': 'Bank transfer'},
                _channel,
                (value) {
                  if (value == _channel) return;
                  _channel = value;
                  _match = null;
                  _provider.clear();
                  _accountName.clear();
                  _accountNumber.clear();
                },
              ),
              if (_channel == 'BANK') ...[
                _text('Bank name', _provider),
                _text('Account name', _accountName),
              ],
              _text(
                _channel == 'BANK' ? 'Account number' : 'Mobile money number',
                _accountNumber,
                keyboard: TextInputType.phone,
              ),
              if (_channel == 'MOMO')
                MomoCheck(
                  controller: _accountNumber,
                  offerSavedNumbers: true,
                  api: widget.api,
                  enabled: !_busy,
                  onMatch: (value) => _match = value,
                ),
              if (widget.method != null)
                TextButton(
                  onPressed: _busy ? null : _stopSharing,
                  child: const Text('Remove receiving details'),
                ),
            ],
            if (mode == 'PROOF') ...[
              _detailLine('Record amount', _cedis(widget.record!.amount)),
              _amountField('Amount paid'),
              ValueListenableBuilder(
                valueListenable: _amount,
                builder: (context, value, _) {
                  final paid = _normalizeAmount(value.text);
                  if (paid == null || paid == widget.record!.amount) {
                    return const SizedBox.shrink();
                  }
                  return const Text(
                    'This differs from the record amount. The recipient can report the difference but cannot confirm the payment.',
                  );
                },
              ),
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
            if (mode == 'CONFIRM')
              CheckboxListTile(
                value: _checkedAccount,
                onChanged: _busy
                    ? null
                    : (value) =>
                          setState(() => _checkedAccount = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                activeColor: tone.lower.textPrimary,
                checkColor: tone.lowerCard,
                side: BorderSide(color: tone.lower.textPrimary, width: 2),
                title: Text(
                  widget.api.shop
                      ? 'I checked the store account and this money arrived.'
                      : 'I checked my account and this money arrived.',
                  style: TextStyle(color: tone.lower.textPrimary),
                ),
              ),
            if (_error != null) _PaymentError(_error!),
            FilledButton(
              onPressed: _busy || _picking ? null : _submit,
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
