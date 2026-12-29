part of 'external_payments_screen.dart';

enum _ComposerStep { amount, number }

/// Send and Request: choose the person and key in the amount, then see the
/// number the money goes to.
///
/// The number is always the recipient's saved receiving number. For Send it
/// belongs to the friend, and the server reveals it only once a record exists;
/// for Request it is the member's own. It is never typed or guessed here.
class _PaymentComposer extends StatefulWidget {
  const _PaymentComposer({
    required this.api,
    required this.kind,
    this.friendshipId,
    this.friendName,
    this.chatSheet = false,
    this.chatDraft,
    this.chatIds,
  }) : assert(!chatSheet || (kind == 'REQUEST' && friendshipId != null));

  final bool chatSheet;
  final ValueNotifier<({String raw, String note})>? chatDraft;
  final Map<(String, String, String), String>? chatIds;

  final ExternalPaymentsApi api;
  final String kind;
  final String? friendshipId;
  final String? friendName;

  @override
  State<_PaymentComposer> createState() => _PaymentComposerState();
}

class _PaymentComposerState extends State<_PaymentComposer> {
  _ComposerStep _step = _ComposerStep.amount;
  Future<List<SendRecipient>>? _friends;
  SendRecipient? _picked;
  String _raw = '';
  final _figure = GlobalKey();
  bool _addingDigit = false;
  int _methodRevision = 0;
  String _note = '';

  ReceivingMethod? _method;
  bool _methodLoading = false;
  bool _methodFailed = false;

  /// Set once the server has created a Send record. From then on the details
  /// are fixed: leaving the page keeps the record.
  ExternalPayment? _record;
  final _requestIds = <(String, String, String), String>{};
  bool _busy = false;
  bool _copied = false;
  String? _error;

  bool get _isRequest => widget.kind == 'REQUEST';
  bool get _fixedFriend => widget.friendshipId != null;
  String? get _friendshipId => widget.friendshipId ?? _picked?.friendshipId;
  String get _friendName {
    final name = (_fixedFriend ? widget.friendName : _picked?.name)?.trim();
    return name == null || name.isEmpty ? 'your friend' : name;
  }

  String? get _amount => _normalizeAmount(AmountInput.wireAmount(_raw) ?? '');
  bool get _ready =>
      (_friendshipId?.isNotEmpty ?? false) && _amount != null && !_busy;

  @override
  void initState() {
    super.initState();
    if (widget.chatSheet) {
      final draft = widget.chatDraft?.value;
      _raw = draft?.raw ?? '';
      _note = draft?.note ?? '';
    }
    if (!_fixedFriend) _friends = widget.api.friends();
  }

  void _rememberDraft() {
    if (widget.chatSheet) {
      widget.chatDraft?.value = (raw: _raw, note: _note);
    }
  }

  void _pick(SendRecipient person) => setState(() {
    _picked = person;
    _error = null;
  });

  Future<void> _choose({bool scan = false}) async {
    final person = await showRecipientSelectorSheet(
      context,
      currentRecipient: _picked,
      requesting: _isRequest,
      openScannerOnShow: scan,
    );
    if (person != null && mounted) _pick(person);
  }

  Future<void> _editNote() async {
    final note = await showPayNoteSheet(context, initial: _note);
    if (note == null || !mounted) return;
    // The server takes one line without control characters.
    setState(
      () => _note = note.replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ').trim(),
    );
  }

  Future<void> _continue() async {
    if (!_ready) return;
    // Every record says what it is for, so ask here instead of refusing later.
    if (_note.isEmpty) await _editNote();
    if (!mounted || !_ready || _note.isEmpty) return;
    setState(() {
      _step = _ComposerStep.number;
      _error = null;
    });
    if (_isRequest) await _loadMethod();
  }

  void _backToAmount() => setState(() {
    _methodRevision++;
    _addingDigit = false;
    _step = _ComposerStep.amount;
    _error = null;
  });

  Future<void> _loadMethod() async {
    // Back and a quick return can leave two reads in flight. Only the latest
    // one may reveal a name and number or enable the request action.
    final revision = ++_methodRevision;
    bool current() => mounted && revision == _methodRevision;

    setState(() {
      _methodLoading = true;
      _methodFailed = false;
      _method = null;
      _error = null;
    });
    try {
      final method = await widget.api.method();
      if (current()) setState(() => _method = method);
    } catch (error) {
      if (current()) {
        setState(() {
          _methodFailed = true;
          _error = _paymentError(error, 'load receiving details');
        });
      }
    } finally {
      if (current()) setState(() => _methodLoading = false);
    }
  }

  Future<void> _editMethod() async {
    await _openPaymentPage<ReceivingMethod>(
      context,
      _ReceivingDetails(api: widget.api),
    );
    if (mounted && _step == _ComposerStep.number) await _loadMethod();
  }

  Future<void> _create() async {
    final friend = _friendshipId;
    final amount = _amount;
    if (_busy || _record != null || friend == null || amount == null) return;
    if (_step != _ComposerStep.number ||
        (_isRequest && (_methodLoading || _methodFailed || _method == null))) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final record = await widget.api.create(
        friendshipId: friend,
        kind: widget.kind,
        amount: amount,
        description: _note,
        // A retry of the same details reuses the ID, so a lost answer cannot
        // create a second record.
        clientRequestId: (widget.chatIds ?? _requestIds).putIfAbsent((
          friend,
          amount,
          _note,
        ), () => const Uuid().v4()),
      );
      if (!mounted) return;
      if (_isRequest) {
        if (widget.chatSheet &&
            (record.archived ||
                record.id.trim().isEmpty ||
                record.kind != 'REQUEST' ||
                record.role != 'RECIPIENT' ||
                record.friendshipId != friend ||
                record.amount != amount ||
                record.description != _note ||
                !const {
                  'AWAITING_PROOF',
                  'AWAITING_RECIPIENT',
                  'RECIPIENT_CONFIRMED',
                  'DISPUTED',
                }.contains(record.status))) {
          setState(() {
            _busy = false;
            _error =
                'Could not verify this request. Check Records before trying again.';
          });
          return;
        }
        Navigator.of(context).pop(record);
        return;
      }
      setState(() {
        _record = record;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      final ownMethodMissing =
          _isRequest &&
          error is ApiException &&
          error.code == 'METHOD_REQUIRED';
      setState(() {
        if (ownMethodMissing) _method = null;
        _error = ownMethodMissing
            ? 'Add your receiving details before requesting a payment.'
            : _paymentError(error, 'save your changes');
        _busy = false;
      });
    }
  }

  Future<void> _copyNumber(String number) async {
    await Clipboard.setData(ClipboardData(text: number));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final onNumber = _step == _ComposerStep.number;
    final returnsToAmount = onNumber && _record == null;
    return PopScope(
      canPop: !_busy && !returnsToAmount,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && returnsToAmount) _backToAmount();
      },
      child: widget.chatSheet
          ? _ChatRequestSheet(
              api: widget.api,
              name: _friendName,
              note: _note,
              raw: _raw,
              addingDigit: _addingDigit,
              figureKey: _figure,
              review: onNumber,
              method: _method,
              methodFailed: _methodFailed,
              methodLoading: _methodLoading,
              busy: _busy,
              error: _error,
              onNote: (text) {
                setState(() => _note = text.trim());
                _rememberDraft();
              },
              onKey: _typeAmount,
              onReview: _ready && _note.isNotEmpty ? _continue : null,
              onEdit: _backToAmount,
              onChangeNumber: _editMethod,
              onRetry: _loadMethod,
              onCreate: _create,
            )
          : Scaffold(
              backgroundColor: Colors.transparent,
              // The note sheet handles the keyboard; the amount keeps its place.
              resizeToAvoidBottomInset: false,
              body: AzMoneyStage(
                mood: _isRequest ? AzMoneyMood.request : AzMoneyMood.send,
                child: SafeArea(
                  bottom: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(returnsToAmount),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) => onNumber
                              ? _numberStep(context)
                              : _amountStep(context, constraints.maxHeight),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _header(bool returnsToAmount) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
    child: Row(
      children: [
        AzStageRoundButton(
          key: const ValueKey('composer-back'),
          icon: returnsToAmount
              ? HugeIconsStroke.arrowLeft01
              : HugeIconsStroke.cancel01,
          onTap: _busy
              ? null
              : returnsToAmount
              ? _backToAmount
              : () => Navigator.of(context).pop(),
          semanticsLabel: returnsToAmount ? 'Back to amount' : 'Close',
        ),
        Expanded(
          child: Builder(
            builder: (context) => Text(
              _isRequest ? 'Request' : 'Send',
              textAlign: TextAlign.center,
              style: AzStageType.pillTitle(
                AzStageSkin.maybeOf(context)!.ink,
              ).copyWith(fontSize: 17),
            ),
          ),
        ),
        if (_step == _ComposerStep.amount && !_fixedFriend)
          AzStageRoundButton(
            icon: HugeIconsStroke.qrCodeScan,
            onTap: () => _choose(scan: true),
            semanticsLabel: 'Scan a friend’s QR code',
          )
        else
          const SizedBox(width: 44),
      ],
    ),
  );

  // ── Who and how much ─────────────────────────────────────────────────────

  void _typeAmount(String key) {
    if (_step != _ComposerStep.amount || _busy) return;
    final next = AmountInput.applyKey(_raw, key);
    if (next == _raw) return;
    setState(() {
      _raw = next;
      _addingDigit = key != 'del' && key != '.';
    });
    _rememberDraft();
    // A short screen or large text can leave the amount behind the keypad
    // after picking a person or editing a note. Move only if it is clipped.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _figure.currentContext;
      if (target == null || _step != _ComposerStep.amount) return;
      final scroll = Scrollable.of(target);
      final box = target.findRenderObject() as RenderBox;
      final viewport = scroll.context.findRenderObject() as RenderBox;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (top < 0 || top + box.size.height > viewport.size.height) {
        scroll.position.ensureVisible(box, alignment: 0.5);
      }
    });
  }

  Widget _amountStep(BuildContext context, double height) {
    final skin = AzStageSkin.maybeOf(context)!;
    final compact = height < 620;
    final notConnected = _picked != null && !_picked!.canReceive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                    child: _fixedFriend
                        ? _fixedParty(skin, compact)
                        : SendParty(
                            recipient: _picked,
                            requesting: _isRequest,
                            emptyLabel: _isRequest ? 'Request from' : 'Send to',
                            lookingUp: false,
                            onChoose: _choose,
                            onClear: () => setState(() => _picked = null),
                            dangerColor: Theme.of(context).colorScheme.error,
                            compact: compact,
                          ),
                  ),
                  if (_picked == null && _friends != null) _friendRail(),
                  if (notConnected)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: _PaymentError(
                        'Add $_friendName as a friend first to record a payment.',
                      ),
                    ),
                  SizedBox(height: compact ? 8 : 18),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _TypedCedis(
                      key: _figure,
                      raw: _raw,
                      compact: compact,
                      addingDigit: _addingDigit,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      _isRequest
                          ? 'They pay you from their own MoMo or bank app'
                          : 'You pay from your own MoMo or bank app',
                      textAlign: TextAlign.center,
                      style: AzStageType.line(skin.inkMuted),
                    ),
                  ),
                  const SizedBox(height: 10),
                  PayNoteLine(
                    note: _note,
                    onTap: _editNote,
                    ink: skin.ink,
                    muted: skin.inkMuted,
                    fill: skin.glass,
                  ),
                ],
              ),
            ),
          ),
        ),
        AzStageLower(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 4, 28, 0),
                child: AmountKeypad(
                  rowHeight: compact ? 48 : 54,
                  onKey: _typeAmount,
                ),
              ),
              _actions([
                AzStagePrimaryButton(
                  label: 'Continue',
                  enabled: _ready,
                  onTap: _continue,
                  semanticsLabel: _ready
                      ? 'Continue to the payment number'
                      : 'Choose a friend and enter an amount to continue',
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }

  Widget _fixedParty(AzStageSkin skin, bool compact) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AzSquircleAvatar(name: _friendName, size: compact ? 56 : 72),
      const SizedBox(height: 8),
      Text(
        _friendName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AzStageType.pillTitle(skin.ink).copyWith(fontSize: 18),
      ),
    ],
  );

  Widget _friendRail() => FutureBuilder(
    future: _friends,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(20),
          child: AzLoadingRows(rows: 3),
        );
      }
      if (snapshot.hasError) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            children: [
              _PaymentError(_paymentError(snapshot.error!, 'load friends')),
              TextButton(
                onPressed: () {
                  setState(() {
                    _friends = widget.api.friends();
                  });
                },
                child: const Text('Retry'),
              ),
            ],
          ),
        );
      }
      final friends = snapshot.requireData;
      if (friends.isEmpty) {
        return const Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Text('Add a friend before creating a payment record.'),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: RecentPeopleRail(
          // The rest are one tap away behind Search.
          people: friends.take(8).toList(),
          requesting: _isRequest,
          onPick: _pick,
          onSearch: _choose,
        ),
      );
    },
  );

  // ── The number the money goes to ─────────────────────────────────────────

  Widget _numberStep(BuildContext context) {
    final skin = AzStageSkin.maybeOf(context)!;
    final record = _record;
    final method = _isRequest ? _method : record?.destination;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'GH₵ ${record?.amount ?? _amount ?? '—'}',
                    style: AzStageType.amount(skin.ink, size: 44),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${_isRequest ? 'from' : 'to'} $_friendName  ·  $_note',
                  textAlign: TextAlign.center,
                  style: AzStageType.line(skin.inkMuted).copyWith(fontSize: 14),
                ),
                const SizedBox(height: 24),
                _numberCard(skin, method),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  _PaymentError(_error!),
                ],
              ],
            ),
          ),
        ),
        AzStageLower(child: _actions(_numberActions())),
      ],
    );
  }

  String _numberHint(ReceivingMethod? method) {
    if (_isRequest) {
      if (method != null) {
        return '$_friendName will see this name and number, and pays you there.';
      }
      if (_methodLoading) return 'Loading your number…';
      return _methodFailed
          ? 'Your number could not be loaded.'
          : 'You have not added a number to be paid on yet.';
    }
    if (method != null) {
      return 'Check that the same name shows in your MoMo or bank app before you pay. Azaman does not move this money.';
    }
    return _record == null
        ? '$_friendName’s number shows here once the record is created. They will be told about it.'
        : 'Receiving details are unavailable for this record. Ask $_friendName for current details before paying.';
  }

  Widget _numberCard(AzStageSkin skin, ReceivingMethod? method) {
    final muted = AzStageType.line(skin.inkMuted).copyWith(fontSize: 14);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: ShapeDecoration(
        color: skin.card,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(40),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isRequest ? 'You get paid on' : 'Pay $_friendName on',
            style: AzStageType.pillTitle(skin.ink).copyWith(fontSize: 16),
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              method?.accountNumber ?? '—',
              key: const ValueKey('payment-number'),
              maxLines: 1,
              style: AzStageType.amount(skin.ink, size: 34),
            ),
          ),
          if (method != null) ...[
            const SizedBox(height: 8),
            Text(
              method.accountName,
              style: AzStageType.pillTitle(skin.ink).copyWith(fontSize: 16),
            ),
            const SizedBox(height: 2),
            Text(
              '${_channelName(method.channel)}  ·  ${method.provider}',
              style: muted,
            ),
            if (method.channel == 'MOMO' && !widget.api.shop)
              CurrentMomoName(method: method, api: widget.api),
            if (!_isRequest)
              TextButton.icon(
                onPressed: () => _copyNumber(method.accountNumber),
                style: TextButton.styleFrom(
                  foregroundColor: skin.ink,
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                icon: Icon(
                  _copied ? HugeIconsStroke.tick02 : HugeIconsStroke.copy01,
                  size: 18,
                ),
                label: Text(_copied ? 'Copied' : 'Copy number'),
              ),
          ],
          const SizedBox(height: 12),
          Text(_numberHint(method), style: muted),
        ],
      ),
    );
  }

  List<Widget> _numberActions() {
    final record = _record;
    if (record != null) {
      return [
        AzStagePrimaryButton(
          label: 'Continue to receipt',
          onTap: () => Navigator.of(context).pop(record),
        ),
      ];
    }
    if (!_isRequest) {
      return [
        AzStagePrimaryButton(
          label: _busy ? 'Submitting…' : 'Create payment record',
          enabled: !_busy,
          onTap: _create,
        ),
      ];
    }
    if (_methodFailed) {
      return [AzStagePrimaryButton(label: 'Retry', onTap: _loadMethod)];
    }
    if (_method == null && !_methodLoading) {
      return [
        AzStagePrimaryButton(
          label: 'Add receiving details',
          onTap: _editMethod,
        ),
      ];
    }
    return [
      AzStagePrimaryButton(
        label: _busy ? 'Submitting…' : 'Create payment request',
        enabled: !_busy && !_methodLoading,
        onTap: _create,
      ),
      const SizedBox(height: 10),
      AzStageSecondaryButton(
        label: 'Change number',
        enabled: !_busy && !_methodLoading,
        onTap: _editMethod,
      ),
    ];
  }

  Widget _actions(List<Widget> children) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      12,
      20,
      12 + MediaQuery.paddingOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// Typing changes the right edge. A balance-style roll replays earlier
/// digits on every key, especially when a thousands separator appears.
/// Here only the newest digit settles, with no obsolete digits in flight.
class _TypedCedis extends StatelessWidget {
  const _TypedCedis({
    super.key,
    required this.raw,
    required this.compact,
    required this.addingDigit,
    this.onTicket = false,
  });

  final bool onTicket;

  final String raw;
  final bool compact;
  final bool addingDigit;

  @override
  Widget build(BuildContext context) {
    final skin = AzStageSkin.maybeOf(context);
    final amount = AmountInput.display(raw);
    final style = AzStageType.amount(
      onTicket ? Colors.white : (raw.isEmpty ? skin!.inkMuted : skin!.ink),
      size: onTicket ? (compact ? 32 : 46) : (compact ? 54 : 68),
    );
    return Semantics(
      key: const ValueKey('composer-figure'),
      liveRegion: true,
      excludeSemantics: true,
      label: '$amount cedis',
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [
            Text(
              'GH₵',
              style: AzStageType.amount(
                onTicket ? Colors.white : skin!.inkMuted,
                size: onTicket ? 20 : (compact ? 28 : 34),
              ),
            ),
            const SizedBox(width: 8),
            if (amount.length > 1)
              Text(amount.substring(0, amount.length - 1), style: style),
            AzTierBuilder(
              builder: (context, tier) {
                final last = Text(amount[amount.length - 1], style: style);
                if (!addingDigit ||
                    tier == AzTier.still ||
                    MediaQuery.disableAnimationsOf(context)) {
                  return last;
                }
                final full = tier == AzTier.full;
                return TweenAnimationBuilder<double>(
                  key: ValueKey(raw),
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: Duration(milliseconds: full ? 150 : 90),
                  curve: Curves.easeOutCubic,
                  child: last,
                  builder: (context, t, child) {
                    if (!full) {
                      return Opacity(opacity: .75 + .25 * t, child: child);
                    }
                    return Transform.translate(
                      key: const ValueKey('composer-digit-arrival'),
                      offset: Offset(0, 5 * (1 - t)),
                      child: Transform.scale(
                        scale: .88 + .12 * t,
                        child: child,
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
