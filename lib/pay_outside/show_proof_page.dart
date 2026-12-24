// lib/pay_outside/show_proof_page.dart
// =============================================================================
// Showing the shop that it was paid. Two ways, with a small picture of what
// the shop will see:
//
//  - the screenshot as it is, which may show the balance;
//  - only the details. The phone reads the screenshot or the pasted message
//    and makes a receipt. The picture and the balance stay on the phone.
//
// The second is chosen from the start, because it gives less away.
// =============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'package:azaman/pay_outside/check_receipt_page.dart';
import 'package:azaman/pay_outside/outside_payment.dart';
import 'package:azaman/pay_outside/payment_message.dart';
import 'package:azaman/pay_outside/picture_text.dart';
import 'package:azaman/services/receipt_request.dart'
    show receiptByteLimit, receiptSubtype;
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:azaman/widgets/scale_tap.dart';

/// Asks for one picture and answers with where it is, or null.
typedef PickPicture = Future<XFile?> Function({required bool small});

Future<XFile?> _pickFromPhone({required bool small}) => ImagePicker().pickImage(
  source: ImageSource.gallery,
  // Reading wants every pixel; sending has a size limit.
  maxHeight: small ? 2400 : null,
  imageQuality: small ? 88 : null,
);

class ShowProofPage extends StatefulWidget {
  const ShowProofPage({
    super.key,
    required this.bill,
    required this.onSend,
    this.reader = const PictureTextReader(),
    this.pick = _pickFromPhone,
  });

  final OutsideBill bill;

  /// Sends what the customer chose. On success the caller moves them on.
  final Future<void> Function(OutsideProof proof) onSend;
  final PictureTextReader reader;
  final PickPicture pick;

  @override
  State<ShowProofPage> createState() => _ShowProofPageState();
}

class _ShowProofPageState extends State<ShowProofPage> {
  final _message = TextEditingController();
  bool _detailsOnly = true;
  bool _pasting = false;
  bool _busy = false;
  bool _sending = false;
  Uint8List? _picture;
  String? _fault;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  void _choose(bool detailsOnly) {
    if (_busy || _sending || detailsOnly == _detailsOnly) return;
    AzamanHaptics.selection();
    setState(() {
      _detailsOnly = detailsOnly;
      _picture = null;
      _pasting = false;
      _fault = null;
    });
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _fault = null;
    });
    try {
      await work();
    } on PictureTextUnavailable catch (e) {
      _fault = e.message;
    } on PlatformException {
      _fault =
          'Azaman could not open your pictures. Check its permission in '
          'your phone settings.';
    } catch (e) {
      _fault = plainError(e, fallback: 'That did not work. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPicture() => _run(() async {
    final file = await widget.pick(small: !_detailsOnly);
    if (file == null) return;
    if (_detailsOnly) {
      final String words;
      try {
        words = await widget.reader.read(file.path);
      } finally {
        unawaited(_forget(file.path));
      }
      if (mounted) _use(words, ReadFrom.picture);
      return;
    }
    final bytes = await file.readAsBytes();
    unawaited(_forget(file.path));
    if (bytes.length > receiptByteLimit || receiptSubtype(bytes) == null) {
      _fault = 'Choose a JPEG or PNG picture up to 3 MB.';
      return;
    }
    _picture = bytes;
  });

  /// The picker leaves a copy of the picture with the app. It holds a balance,
  /// so it goes as soon as it was used. The customer's own picture stays.
  Future<void> _forget(String path) async {
    try {
      final ours = (await getTemporaryDirectory()).path;
      if (path.startsWith(ours)) await File(path).delete();
    } catch (_) {
      // The phone clears its own temporary files.
    }
  }

  void _use(String words, ReadFrom from) {
    final found = messageForBill(
      readPaymentMessages(words),
      expectedPesewas: widget.bill.pesewas,
      receiverName: widget.bill.accounts.firstOrNull?.name,
      receiverNumber: widget.bill.accounts.firstOrNull?.number,
    );
    final said = from == ReadFrom.picture ? 'picture' : 'message';
    final refusal = switch (found?.kind) {
      null =>
        'There is no payment in this $said. Choose the one your network sent '
            'when you paid.',
      PaymentMessageKind.received =>
        'This $said is about money you received. Choose the one for the '
            'payment you made.',
      PaymentMessageKind.cash =>
        'This $said is about cash at an agent. Choose the one for the payment '
            'you made.',
      PaymentMessageKind.notDone =>
        'This $said says the payment did not go through. Check with your '
            'network before you pay again.',
      PaymentMessageKind.sent || PaymentMessageKind.unclear => null,
    };
    if (refusal != null) {
      setState(() => _fault = refusal);
      return;
    }
    _message.clear();
    _pasting = false;
    _check(found, from);
  }

  void _check(PaymentMessage? read, ReadFrom from) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CheckReceiptPage(
          bill: widget.bill,
          read: read,
          readFrom: from,
          onSend: widget.onSend,
        ),
      ),
    );
  }

  Future<void> _paste() async {
    final held = await Clipboard.getData(Clipboard.kTextPlain);
    final text = held?.text?.trim() ?? '';
    if (!mounted) return;
    setState(() {
      _fault = text.isEmpty ? 'There is nothing copied yet.' : null;
      if (text.isNotEmpty) _message.text = text;
    });
  }

  Future<void> _sendPicture() async {
    final picture = _picture;
    if (picture == null || _sending) return;
    AzamanHaptics.commit();
    setState(() {
      _sending = true;
      _fault = null;
    });
    try {
      await widget.onSend(PictureProof(picture));
    } catch (e) {
      _fault = plainError(e, fallback: 'It was not sent. Try again.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    sending: _sending,
    sendingMessage: 'Still sending. Wait a moment for the answer.',
    child: AzPaperPage(
      title: 'I have paid',
      accent: widget.bill.shopAccent,
      builder: (context, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzPaper(
            tone: look.tone,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AzPaperTitle('Show the shop you paid', colour: look.print),
                const SizedBox(height: 4),
                Text(
                  'Choose what ${widget.bill.shopName} sees.',
                  style: AzText.body.copyWith(color: look.tone.soft),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _option(
            look,
            on: _detailsOnly,
            title: 'Send only the details',
            text:
                'Your phone reads the picture and makes a receipt. The picture '
                'and your balance stay on your phone.',
            mini: _MiniReceipt(look: look),
            onTap: () => _choose(true),
          ),
          const SizedBox(height: 10),
          _option(
            look,
            on: !_detailsOnly,
            title: 'Send the screenshot',
            text:
                'The whole picture, as it is. The shop will see your balance '
                'if it is in the picture.',
            mini: const _MiniScreenshot(),
            onTap: () => _choose(false),
          ),
          if (_fault case final fault?)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  fault,
                  key: const ValueKey('proof-fault'),
                  textAlign: TextAlign.center,
                  style: AzText.body.copyWith(
                    color: look.onGround,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 18),
          if (_picture case final picture?)
            ..._preview(look, picture)
          else if (_pasting)
            ..._pasteBox(look)
          else ...[
            AzPaperButton(
              key: const ValueKey('proof-pick'),
              label: _busy
                  ? (_detailsOnly ? 'Reading the picture' : 'Opening')
                  : 'Choose the screenshot',
              icon: HugeIconsStroke.image01,
              colour: look.onGround,
              solid: true,
              height: 54,
              busy: _busy,
              onTap: _pickPicture,
            ),
            if (_detailsOnly) ...[
              const SizedBox(height: 10),
              AzPaperButton(
                key: const ValueKey('proof-paste'),
                label: 'Paste the message instead',
                icon: HugeIconsStroke.message01,
                colour: look.onGround,
                onTap: _busy
                    ? null
                    : () => setState(() {
                        _pasting = true;
                        _fault = null;
                      }),
              ),
              const SizedBox(height: 10),
              AzPaperButton(
                key: const ValueKey('proof-type'),
                label: 'Type the details',
                icon: HugeIconsStroke.edit02,
                colour: look.onGround,
                onTap: _busy ? null : () => _check(null, ReadFrom.typed),
              ),
            ],
          ],
        ],
      ),
    ),
  );

  Widget _option(
    AzPaperLook look, {
    required bool on,
    required String title,
    required String text,
    required Widget mini,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    selected: on,
    inMutuallyExclusiveGroup: true,
    label: '$title. $text',
    onTap: onTap,
    excludeSemantics: true,
    child: ScaleTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: ShapeDecoration(
          color: look.tone.sheet,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(40),
            side: BorderSide(
              color: on ? look.print : look.tone.rule,
              width: on ? 2.5 : 1,
            ),
          ),
        ),
        child: Row(
          children: [
            // At large text the words need the room more than the picture.
            if (MediaQuery.textScalerOf(context).scale(1) <= 1.3) ...[
              SizedBox(width: 84, height: 108, child: mini),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: AzText.bodyL.copyWith(
                            color: look.tone.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: on ? look.print : null,
                          border: Border.all(
                            color: on ? look.print : look.tone.soft,
                            width: 1.5,
                          ),
                        ),
                        child: on
                            ? Icon(
                                HugeIconsStroke.tick02,
                                size: 14,
                                color: look.tone.sheet,
                              )
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    text,
                    style: AzText.body.copyWith(
                      color: look.tone.soft,
                      height: 1.4,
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

  List<Widget> _pasteBox(AzPaperLook look) => [
    TextField(
      key: const ValueKey('proof-message'),
      controller: _message,
      minLines: 4,
      maxLines: 8,
      autofocus: true,
      autocorrect: false,
      enableSuggestions: false,
      inputFormatters: [LengthLimitingTextInputFormatter(4000)],
      onChanged: (_) => setState(() => _fault = null),
      style: AzText.bodyL.copyWith(color: look.tone.ink),
      cursorColor: look.print,
      decoration: InputDecoration(
        hintText: 'The message your network sent you',
        hintStyle: AzText.bodyL.copyWith(color: look.tone.soft),
        filled: true,
        fillColor: look.tone.sheet,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    const SizedBox(height: 10),
    AzPaperButton(
      key: const ValueKey('proof-read'),
      label: _message.text.trim().isEmpty ? 'Paste' : 'Make the receipt',
      icon: HugeIconsStroke.invoice01,
      colour: look.onGround,
      solid: true,
      height: 54,
      onTap: () => _message.text.trim().isEmpty
          ? _paste()
          : _use(_message.text, ReadFrom.message),
    ),
    const SizedBox(height: 10),
    AzPaperButton(
      label: 'Choose a screenshot',
      icon: HugeIconsStroke.image01,
      colour: look.onGround,
      onTap: () => setState(() {
        _pasting = false;
        _fault = null;
        _message.clear();
      }),
    ),
  ];

  List<Widget> _preview(AzPaperLook look, Uint8List picture) => [
    ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: Image.memory(
          picture,
          key: const ValueKey('proof-preview'),
          semanticLabel: 'The screenshot you chose',
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => Text(
            'This picture cannot be shown. Choose another one.',
            textAlign: TextAlign.center,
            style: AzText.body.copyWith(color: look.onGround),
          ),
        ),
      ),
    ),
    const SizedBox(height: 14),
    AzPaperButton(
      key: const ValueKey('proof-send'),
      label: 'Send to ${widget.bill.shopName}',
      icon: HugeIconsStroke.sent,
      colour: look.onGround,
      solid: true,
      height: 54,
      busy: _sending,
      onTap: _sendPicture,
    ),
    const SizedBox(height: 10),
    AzPaperButton(
      label: 'Choose another',
      icon: HugeIconsStroke.image01,
      colour: look.onGround,
      onTap: _sending ? null : () => setState(() => _picture = null),
    ),
  ];
}

/// What the shop sees when the whole screenshot goes: a message with the
/// balance marked in it.
class _MiniScreenshot extends StatelessWidget {
  const _MiniScreenshot();

  @override
  Widget build(BuildContext context) {
    Widget bar(double share, {Color colour = const Color(0xFF9AA5AD)}) =>
        FractionallySizedBox(
          widthFactor: share,
          alignment: Alignment.centerLeft,
          child: Container(
            height: 5,
            margin: const EdgeInsets.only(bottom: 5),
            decoration: BoxDecoration(
              color: colour,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF20262B),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 16, 7, 8),
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            padding: const EdgeInsets.fromLTRB(7, 8, 7, 3),
            decoration: BoxDecoration(
              color: const Color(0xFF3A434A),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                bar(1),
                bar(0.8),
                bar(0.62, colour: const Color(0xFFF2C14E)),
                bar(1),
                bar(0.5),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the shop sees when only the details go: a small receipt.
class _MiniReceipt extends StatelessWidget {
  const _MiniReceipt({required this.look});
  final AzPaperLook look;

  @override
  Widget build(BuildContext context) {
    Widget bar(double share) => FractionallySizedBox(
      widthFactor: share,
      alignment: Alignment.centerLeft,
      child: Container(
        height: 4,
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: look.tone.rule,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
    return Transform.rotate(
      angle: -0.035,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.lerp(look.tone.sheet, Colors.white, 0.5),
          borderRadius: BorderRadius.circular(4),
          boxShadow: const [
            BoxShadow(
              color: Color(0x2E141916),
              blurRadius: 7,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Receipt',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: 'DMSerifDisplay',
                  fontSize: 13,
                  height: 1.2,
                  color: look.print,
                ),
              ),
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(vertical: 7),
                color: look.tone.ink,
              ),
              bar(1),
              bar(0.85),
              bar(0.6),
              const Spacer(),
              Container(height: 1, color: look.tone.ink),
              const SizedBox(height: 5),
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  width: 40,
                  height: 7,
                  decoration: BoxDecoration(
                    color: look.tone.ink,
                    borderRadius: BorderRadius.circular(2),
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
