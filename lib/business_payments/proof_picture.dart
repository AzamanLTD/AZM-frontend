// lib/business_payments/proof_picture.dart
// =============================================================================
// The pictures a customer sent as proof. They are private, so they are asked
// for with the person's own sign-in, kept only while the page is open, and
// never stored on the phone.
// =============================================================================

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/assistant/assistant_routes.dart';
import 'package:azaman/business_payments/shop_payment.dart';
import 'package:azaman/business_payments/shop_payments_api.dart';
import 'package:azaman/services/screen_turning.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/skeleton_loader.dart';

class ProofPictures extends ConsumerStatefulWidget {
  const ProofPictures({
    super.key,
    required this.payment,
    required this.proof,
    required this.look,
  });

  final ShopPayment payment;
  final PaymentProof proof;
  final AzPaperLook look;

  @override
  ConsumerState<ProofPictures> createState() => _ProofPicturesState();
}

class _ProofPicturesState extends ConsumerState<ProofPictures> {
  static const _height = 340.0;

  final _read = <int, Uint8List>{};
  Object? _fault;
  int _shown = 0;

  List<int> get _numbers => widget.proof.pictures;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final api = ref.read(shopPaymentsApiProvider);
    try {
      for (final number in _numbers) {
        if (_read.containsKey(number)) continue;
        final bytes = await api.picture(
          widget.payment,
          widget.proof.number,
          number,
        );
        if (!mounted) return;
        setState(() => _read[number] = bytes);
      }
    } catch (error) {
      if (mounted) setState(() => _fault = error);
    }
  }

  String _name(int index) => _numbers.length == 1
      ? 'Picture ${widget.payment.customer} sent'
      : 'Picture ${index + 1} of ${_numbers.length} '
            '${widget.payment.customer} sent';

  void _enlarge(int index) => unawaited(
    pushWithScaledTransition<void>(
      context,
      _WholePicture(bytes: _read[_numbers[index]]!, name: _name(index)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipPath(
          clipper: ShapeBorderClipper(
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(34),
            ),
          ),
          child: ColoredBox(
            color: look.print.withValues(alpha: 0.09),
            child: SizedBox(
              height: _height,
              child: PageView.builder(
                itemCount: _numbers.length,
                onPageChanged: (i) => setState(() => _shown = i),
                itemBuilder: (context, i) => _one(i),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _numbers.length == 1
              ? 'Tap the picture to read it.'
              : '${_shown + 1} of ${_numbers.length}. Swipe for the others, '
                    'tap to read one.',
          textAlign: TextAlign.center,
          style: AzText.bodyS.copyWith(color: look.tone.soft),
        ),
      ],
    );
  }

  Widget _one(int i) {
    final look = widget.look;
    final bytes = _read[_numbers[i]];
    if (bytes != null) {
      return Semantics(
        button: true,
        image: true,
        label: '${_name(i)}. Opens it large.',
        onTap: () => _enlarge(i),
        excludeSemantics: true,
        child: ScaleTap(
          onTap: () => _enlarge(i),
          // A tap beside a narrow picture opens it too.
          child: Container(
            color: Colors.transparent,
            padding: const EdgeInsets.all(10),
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) =>
                  _words('This picture cannot be shown.'),
            ),
          ),
        ),
      );
    }
    if (_fault case final fault?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _words(
                plainError(fault, fallback: 'The picture could not be opened.'),
              ),
              const SizedBox(height: 12),
              AzPaperButton(
                label: 'Try again',
                icon: HugeIconsStroke.refresh,
                colour: look.print,
                onTap: () {
                  setState(() => _fault = null);
                  unawaited(_load());
                },
              ),
            ],
          ),
        ),
      );
    }
    return const Padding(
      padding: EdgeInsets.all(10),
      child: SkeletonBlock(height: _height - 20),
    );
  }

  Widget _words(String text) => Center(
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: AzText.body.copyWith(color: widget.look.tone.ink, height: 1.4),
    ),
  );
}

/// One picture on the whole screen, to pull larger.
class _WholePicture extends StatefulWidget {
  const _WholePicture({required this.bytes, required this.name});

  final Uint8List bytes;
  final String name;

  @override
  State<_WholePicture> createState() => _WholePictureState();
}

class _WholePictureState extends State<_WholePicture>
    with ScreenMayTurn, HideAssistant {
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        Positioned.fill(
          child: InteractiveViewer(
            maxScale: 5,
            child: Image.memory(
              widget.bytes,
              fit: BoxFit.contain,
              semanticLabel: widget.name,
            ),
          ),
        ),
        SafeArea(
          child: IconButton(
            tooltip: 'Close',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            style: IconButton.styleFrom(backgroundColor: Colors.black54),
            icon: const Icon(HugeIconsStroke.cancel01, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
      ],
    ),
  );
}
