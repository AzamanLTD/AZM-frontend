part of 'external_payments_screen.dart';

/// An inline draft and a delivered request share a silhouette. Callers supply
/// only what can be shown in the thread, never a destination or proof.
class ChatRequestTicket extends StatelessWidget {
  const ChatRequestTicket({
    super.key,
    required this.name,
    required this.amount,
    required this.note,
    required this.status,
    this.noteEditor,
    this.caption = 'Money request',
    this.isMe = true,
    this.animateEntry = false,
    this.amountEditor,
  });

  final String name, amount, note, status, caption;
  final Widget? noteEditor, amountEditor;
  final bool isMe, animateEntry;

  @override
  Widget build(BuildContext context) {
    final composing = amountEditor != null;
    final tight = !composing || MediaQuery.sizeOf(context).height <= 660;
    final radius = Radius.circular(tight ? 18 : 23);
    final ticket = ClipPath(
      clipper: _RequestCut(),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xff183caf),
          borderRadius: BorderRadius.only(
            topLeft: radius,
            topRight: radius,
            bottomLeft: isMe ? radius : const Radius.circular(6),
            bottomRight: isMe ? const Radius.circular(6) : radius,
          ),
        ),
        child: DefaultTextStyle(
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                top: 12,
                right: 0,
                width: composing ? 145 : 102,
                height: 120,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: AzTierBuilder(
                      builder: (context, tier) {
                        final moving =
                            composing &&
                            tier == AzTier.full &&
                            !MediaQuery.disableAnimationsOf(context);
                        return TweenAnimationBuilder<double>(
                          duration: moving
                              ? const Duration(milliseconds: 180)
                              : Duration.zero,
                          tween: Tween(end: moving ? amount.length * .32 : 0.0),
                          curve: Curves.easeOutCubic,
                          builder: (context, phase, _) =>
                              CustomPaint(painter: _RequestInk(phase)),
                        );
                      },
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  tight ? 16 : 21,
                  tight ? 12 : 18,
                  tight ? 16 : 21,
                  0,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            name.toUpperCase(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xff294cb7),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Text(
                                status,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: tight ? 4 : 8),
                      child:
                          amountEditor ??
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'GH₵ $amount',
                              style: AzStageType.amount(Colors.white, size: 32),
                            ),
                          ),
                    ),
                    noteEditor ??
                        Text(
                          note,
                          maxLines: composing ? null : 2,
                          overflow: composing ? null : TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15),
                        ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 43,
                      child: CustomPaint(
                        painter: const _RequestRule(),
                        child: Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(caption),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'Azaman',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!animateEntry) return ticket;
    return AzTierBuilder(
      builder: (context, tier) {
        if (tier == AzTier.still || MediaQuery.disableAnimationsOf(context)) {
          return ticket;
        }
        final full = tier == AzTier.full;
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          curve: Curves.easeOutCubic,
          duration: Duration(milliseconds: full ? 320 : 110),
          child: ticket,
          builder: (context, t, child) => Opacity(
            opacity: .65 + .35 * t,
            child: full
                ? Transform.translate(
                    offset: Offset(0, 18 * (1 - t)),
                    child: Transform.scale(
                      alignment: Alignment.bottomRight,
                      scale: 1.06 - .06 * t,
                      child: child,
                    ),
                  )
                : child,
          ),
        );
      },
    );
  }
}

class _RequestCut extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addOval(Rect.fromCircle(center: Offset(0, size.height - 43), radius: 8))
    ..addOval(
      Rect.fromCircle(center: Offset(size.width, size.height - 43), radius: 8),
    );

  @override
  bool shouldReclip(_RequestCut oldClipper) => false;
}

class _RequestRule extends CustomPainter {
  const _RequestRule();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()..color = const Color(0x66ffffff);
    for (double x = -6; x < size.width + 6; x += 7) {
      canvas.drawLine(Offset(x, 0), Offset(x + 4, 0), pen);
    }
  }

  @override
  bool shouldRepaint(_RequestRule oldDelegate) => false;
}

class _RequestInk extends CustomPainter {
  const _RequestInk(this.phase);
  final double phase;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint();
    for (int row = 0; row < 20; row++) {
      final y = row * 5.5;
      ink.color = y < 58 ? const Color(0xff81e6ff) : const Color(0xffffc187);
      for (double x = row.isEven ? 0 : 2.75; x < size.width; x += 5.5) {
        final distance = (y - 48 - 24 * math.cos(x / 26 + phase)).abs();
        final radius = (1 - distance / 38) * x / size.width * 2.65;
        if (radius > .25) canvas.drawCircle(Offset(x, y), radius, ink);
      }
    }
  }

  @override
  bool shouldRepaint(_RequestInk oldDelegate) => oldDelegate.phase != phase;
}

class _ChatRequestSheet extends StatefulWidget {
  const _ChatRequestSheet({
    required this.api,
    required this.name,
    required this.note,
    required this.raw,
    required this.addingDigit,
    required this.figureKey,
    required this.review,
    required this.method,
    required this.methodFailed,
    required this.methodLoading,
    required this.busy,
    required this.error,
    required this.onNote,
    required this.onKey,
    required this.onReview,
    required this.onEdit,
    required this.onChangeNumber,
    required this.onRetry,
    required this.onCreate,
  });

  final ExternalPaymentsApi api;
  final String name, note, raw;
  final Key figureKey;
  final bool addingDigit, review, methodFailed, methodLoading, busy;
  final ReceivingMethod? method;
  final String? error;
  final ValueChanged<String> onNote, onKey;
  final VoidCallback? onReview;
  final VoidCallback onEdit, onChangeNumber, onRetry, onCreate;

  @override
  State<_ChatRequestSheet> createState() => _ChatRequestSheetState();
}

class _ChatRequestSheetState extends State<_ChatRequestSheet> {
  final _noteFocus = FocusNode();
  double _drag = 0;
  bool _dragging = false;
  static const _ink = Color(0xff142238);
  static const _blue = Color(0xff2147cd);

  @override
  void dispose() {
    _noteFocus.dispose();
    super.dispose();
  }

  void _close() {
    if (!widget.busy) Navigator.of(context).pop();
  }

  void _settle({double? velocity}) {
    if (velocity != null &&
        !widget.busy &&
        (_drag > 90 || (_drag > 15 && velocity > 800))) {
      _close();
      return;
    }
    setState(() {
      _dragging = false;
      _drag = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.height <= 660 || size.width < 350;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final body = Material(
      color: const Color(0xfffff4e5),
      textStyle: const TextStyle(color: _ink, fontSize: 15),
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) {
                  if (widget.busy) return;
                  setState(() {
                    _dragging = true;
                    _drag = math.max(0.0, _drag + d.delta.dy);
                  });
                },
                onVerticalDragEnd: (d) =>
                    _settle(velocity: d.primaryVelocity ?? 0),
                onVerticalDragCancel: () => _settle(),
                child: Column(
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 9),
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xffc9bcac),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              widget.review
                                  ? 'Check your request'
                                  : 'Request from ${widget.name}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'DMSerifDisplay',
                                fontSize: compact ? 23 : 28,
                                letterSpacing: -.4,
                                height: 1.08,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('chat-request-close'),
                          tooltip: 'Close',
                          color: _ink,
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          onPressed: widget.busy ? null : _close,
                          icon: const Icon(HugeIconsStroke.cancel01),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  key: ValueKey(widget.review),
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ChatRequestTicket(
                        name: widget.name,
                        amount: AmountInput.display(widget.raw),
                        note: widget.note,
                        status: widget.review ? 'Review' : 'Draft',
                        amountEditor: _TypedCedis(
                          key: widget.figureKey,
                          raw: widget.raw,
                          compact: compact,
                          addingDigit: widget.addingDigit && !widget.review,
                          onTicket: true,
                        ),
                        noteEditor: widget.review
                            ? null
                            : TextFormField(
                                key: const ValueKey('chat-request-note'),
                                initialValue: widget.note,
                                focusNode: _noteFocus,
                                onChanged: widget.onNote,
                                inputFormatters: [
                                  FilteringTextInputFormatter.deny(
                                    RegExp(r'[\x00-\x1f\x7f]+'),
                                    replacementString: ' ',
                                  ),
                                  LengthLimitingTextInputFormatter(
                                    kPayNoteMaxLength,
                                  ),
                                ],
                                textInputAction: TextInputAction.done,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                ),
                                cursorColor: Colors.white,
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                  contentPadding: EdgeInsets.zero,
                                  constraints: BoxConstraints(minHeight: 48),
                                  hintText: 'What’s it for?',
                                  hintStyle: TextStyle(
                                    color: Color(0xffe4ecff),
                                  ),
                                ),
                              ),
                      ),
                      if (widget.review)
                        ..._review()
                      else if (keyboard == 0) ...[
                        SizedBox(height: compact ? 6 : 12),
                        _pad(compact, size.height),
                      ],
                      SizedBox(height: compact ? 6 : 12),
                      _action(),
                      if (widget.review)
                        TextButton(
                          key: const ValueKey('chat-request-edit'),
                          onPressed: widget.busy ? null : widget.onEdit,
                          style: TextButton.styleFrom(
                            foregroundColor: _blue,
                            minimumSize: const Size(48, 48),
                          ),
                          child: const Text('Edit request'),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: AzTierBuilder(
        builder: (context, tier) {
          final moving =
              tier == AzTier.full && !MediaQuery.disableAnimationsOf(context);
          return TweenAnimationBuilder<double>(
            tween: Tween(end: _drag),
            duration: moving && !_dragging
                ? const Duration(milliseconds: 180)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            builder: (context, y, child) =>
                Transform.translate(offset: Offset(0, y), child: child),
            child: AnimatedSize(
              alignment: Alignment.bottomCenter,
              duration: moving
                  ? const Duration(milliseconds: 240)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              child: body,
            ),
          );
        },
      ),
    );
  }

  Widget _pad(bool compact, double height) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', 'del'];
    final gap = compact ? 2.0 : 5.0;
    Widget button(String key) => Expanded(
      child: Padding(
        padding: EdgeInsets.all(gap / 2),
        child: SizedBox(
          height: (height * .07).clamp(48.0, 61.0).toDouble(),
          child: TextButton(
            key: ValueKey('chat-request-key-$key'),
            onPressed: () {
              _noteFocus.unfocus();
              widget.onKey(key);
            },
            style: TextButton.styleFrom(
              backgroundColor: const Color(0xfffffaf1),
              foregroundColor: _ink,
              overlayColor: const Color(0xffff9b3d),
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            child: key == 'del'
                ? const Icon(
                    HugeIconsStroke.arrowLeft01,
                    semanticLabel: 'Delete',
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      key,
                      semanticsLabel: AmountKeypad.semanticLabel(key),
                      style: AzStageType.key(_ink),
                    ),
                  ),
          ),
        ),
      ),
    );
    return Column(
      children: [
        for (int r = 0; r < 4; r++)
          Row(children: [for (int c = 0; c < 3; c++) button(keys[r * 3 + c])]),
      ],
    );
  }

  List<Widget> _review() {
    final method = widget.method;
    final number = method?.accountNumber ?? '';
    return [
      const SizedBox(height: 14),
      if (widget.methodLoading)
        const Text('Loading your number…')
      else if (method != null) ...[
        Text(
          'Receiving on ${number.length > 4 ? '••• ••• ${number.substring(number.length - 4)}' : '—'}',
        ),
        Text('Account name  ${method.accountName}'),
        Text('${_channelName(method.channel)}  ·  ${method.provider}'),
        if (method.channel == 'MOMO' && !widget.api.shop)
          CurrentMomoName(method: method, api: widget.api),
        const SizedBox(height: 6),
        Text(
          '${widget.name} will see your name and number. They pay you outside Azaman.',
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: _blue,
            minimumSize: const Size(48, 48),
          ),
          onPressed: widget.busy ? null : widget.onChangeNumber,
          child: const Text('Change number'),
        ),
      ] else if (!widget.methodFailed)
        const Text('Add the number you want to be paid on.'),
      if (widget.error != null)
        Semantics(
          liveRegion: true,
          child: Text(
            widget.error!,
            style: const TextStyle(color: Color(0xff9a2325)),
          ),
        ),
    ];
  }

  Widget _action() {
    final (label, action) = switch (widget.review) {
      false => ('Review request', widget.onReview),
      true when widget.methodFailed => ('Retry', widget.onRetry),
      true when widget.methodLoading => ('Loading…', null),
      true when widget.method == null => (
        'Add receiving details',
        widget.onChangeNumber,
      ),
      true when widget.busy => ('Submitting…', null),
      true => ('Create payment request', widget.onCreate),
    };
    return FilledButton(
      key: ValueKey(
        widget.review ? 'chat-request-send' : 'chat-request-review',
      ),
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 55),
        backgroundColor: _blue,
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xffe3dbd1),
        disabledForegroundColor: const Color(0xff6c645b),
      ),
      onPressed: action == null
          ? null
          : () {
              _noteFocus.unfocus();
              action();
            },
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}
