// lib/work/shop/customer_phone.dart
// =============================================================================
// THE CUSTOMER'S PHONE BESIDE THE TILL'S BASKET: one quiet row that offers it,
// then says who is watching; the page that asks for their code; and the
// receipt they scan when nobody was connected.
//
// Benchmarks: Alipay and WeChat Pay (the shop scans a short-lived code on the
// customer's phone) and Square (the receipt is offered at the end, never
// before). Nothing here holds up a sale.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/work/shop/live_basket.dart';
import 'package:azaman/work/shop/shop_data.dart' show PhoneReceipt;
import 'package:azaman/work/shop/till_scan_page.dart';
import 'package:azaman/work/work_ui.dart';

typedef TillScanner = Future<String?> Function(BuildContext context);

/// A quiet row of the till: what it is, and what a tap does.
class TillRow extends ConsumerWidget {
  const TillRow({
    super.key,
    required this.words,
    required this.onTap,
    this.icon,
    this.leading,
    this.under,
    this.act,
  });

  final String words;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? leading;
  final String? under;

  /// Named when a tap does something here; an arrow says it opens a page.
  final String? act;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                leading ?? Icon(icon, size: 20, color: colors.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        words,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (under != null)
                        Text(
                          under!,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (act != null)
                  Text(
                    act!,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                else
                  Icon(
                    HugeIconsStroke.arrowRight01,
                    size: 18,
                    color: colors.textSecondary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Why nobody is on the basket any more. The sale goes on either way.
String goneWords(GoneCustomer gone) {
  if (gone.asked) {
    return gone.by == 'TIME'
        ? 'They did not answer. Ask them to show their shopping code.'
        : 'They said this basket is not theirs.';
  }
  final who = gone.name ?? 'The customer';
  return gone.by == 'CUSTOMER'
      ? '$who took this basket off their phone. Carry on as usual.'
      : '$who no longer sees this basket. Ask them to show a new code.';
}

class CustomerPhoneRow extends ConsumerWidget {
  const CustomerPhoneRow({
    super.key,
    required this.workplaceId,
    this.branchId,
    this.scanner,
  });

  final String workplaceId;
  final String? branchId;
  final TillScanner? scanner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(customerPhoneProvider(workplaceId));
    final phone = ref.read(customerPhoneProvider(workplaceId).notifier);
    final basket = now.basket;
    if (basket != null) {
      final name = basket.name ?? 'The customer';
      return Semantics(
        liveRegion: true,
        child: TillRow(
          key: const ValueKey('customer-phone'),
          icon: HugeIconsStroke.smartPhone01,
          leading: basket.asking
              ? null
              : AzAvatar(name: name, imageUrl: basket.picture, size: 36),
          words: basket.asking ? 'Asking their phone' : name,
          under: basket.asking
              ? 'They say yes on it.'
              : now.behind
              ? 'The last change has not reached their phone yet.'
              : 'Sees this on their phone',
          act: basket.asking ? 'Cancel' : 'Let go',
          onTap: phone.letGo,
        ),
      );
    }
    return Column(
      children: [
        if (now.gone case final gone?)
          Semantics(
            liveRegion: true,
            child: TillRow(
              key: const ValueKey('customer-gone'),
              icon: HugeIconsStroke.informationCircle,
              words: goneWords(gone),
              act: 'Close',
              onTap: phone.seen,
            ),
          ),
        TillRow(
          key: const ValueKey('customer-phone'),
          icon: HugeIconsStroke.smartPhone01,
          words: 'Show it on their phone',
          onTap: () => pushWithHorizontalTransition<void>(
            context,
            CustomerCodePage(
              workplaceId: workplaceId,
              branchId: branchId,
              scanner: scanner,
              current: () =>
                  context.mounted &&
                  identical(
                    ref.read(customerPhoneProvider(workplaceId).notifier),
                    phone,
                  ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The customer's code, scanned or typed.
class CustomerCodePage extends ConsumerStatefulWidget {
  const CustomerCodePage({
    super.key,
    required this.workplaceId,
    this.branchId,
    this.scanner,
    this.current,
  });

  final String workplaceId;
  final String? branchId;
  final TillScanner? scanner;
  final bool Function()? current;

  @override
  ConsumerState<CustomerCodePage> createState() => _CustomerCodePageState();
}

class _CustomerCodePageState extends ConsumerState<CustomerCodePage> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _connect(String code) async {
    if (_busy || code.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(customerPhoneProvider(widget.workplaceId).notifier)
          .connect(
            code,
            branchId: widget.branchId,
            current: () => mounted && (widget.current?.call() ?? true),
          );
      if (!mounted) return;
      AzamanHaptics.confirm();
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _error = plainError(e);
      });
    }
  }

  Future<void> _scan() async {
    final code =
        await (widget.scanner ??
            (context) =>
                scanAtTill(context, title: 'Scan their code'))(context);
    if (code != null && mounted) await _connect(code);
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the basket's phone while this page covers the till.
    ref.watch(customerPhoneProvider(widget.workplaceId));
    return SettingsPage(
      title: 'Their phone',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'What is their code?',
            look: look,
            under:
                'With four digits or their full Azaman number, they approve '
                'on their phone. A six-digit shopping code connects straight away.',
            error: _error,
            errorKey: const ValueKey('customer-code-error'),
          ),
          SettingsButton(
            key: const ValueKey('customer-code-scan'),
            look: look,
            icon: HugeIconsStroke.qrCode,
            label: 'Scan it',
            solid: _code.text.trim().isEmpty,
            onTap: _busy ? null : _scan,
          ),
          const SizedBox(height: 12),
          StepField(
            key: const ValueKey('customer-code'),
            tone: tone,
            look: look,
            controller: _code,
            label: '4 or 6 digits, or full Azaman number',
            keyboard: TextInputType.visiblePassword,
            capitals: TextCapitalization.characters,
            onChanged: () => setState(() => _error = null),
            onDone: () => _connect(_code.text),
          ),
          if (_code.text.trim().isNotEmpty)
            StepButtons(
              nextKey: const ValueKey('customer-code-connect'),
              look: look,
              label: 'Show it on their phone',
              busy: _busy,
              onNext: () => _connect(_code.text),
            ),
        ],
      ),
    );
  }
}

/// The receipt, without paper: on the customer's phone already, or a code they
/// scan now.
class ReceiptForPhone extends ConsumerWidget {
  const ReceiptForPhone({super.key, required this.receipt, this.name});

  final PhoneReceipt receipt;
  final String? name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (receipt.kept) {
      return WorkNote(
        key: const ValueKey('receipt-on-phone'),
        kind: WorkNoteKind.info,
        icon: HugeIconsStroke.smartPhone01,
        text: name == null
            ? 'The receipt is on the customer’s phone.'
            : 'The receipt is on $name’s phone.',
      );
    }
    final colors = ref.watch(themeProvider).colors;
    return Column(
      children: [
        Semantics(
          label: 'The receipt’s code, for the customer to scan',
          image: true,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: QrImageView(
              key: const ValueKey('receipt-qr'),
              data: receipt.url,
              size: 150,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'They scan this for their receipt. No paper.',
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      ],
    );
  }
}
