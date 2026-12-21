// =============================================================================
// AZAMAN — REQUEST WIDGETS
//
// The pieces the Pay screen adds for asking for money:
//
//   SplitSharesList        one row per friend in a split: face, name and the
//                          amount asked. Equal by default; tap an amount to
//                          set a different one, tap again to reset.
//   showShareAmountSheet   the small sheet that edits one person's amount.
//   showRequestLinkSheet   after a link request is created: a white QR tile,
//                          the link, reason chips for the message, Copy and
//                          Share. Shown only when the server returned a link.
//
// Nothing here marks a request as paid: it can only be asked for, shared or
// cancelled, and "paid" arrives from the server.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/send/send_party.dart' show AzSquircleAvatar;

/// The reasons offered for a request link's message. They shape the text a
/// member shares; the server request itself carries no reason.
const List<String> kRequestReasons = [
  'Rent',
  'Food',
  'Transport',
  'Gift',
  'Bills',
  'Other',
];

/// The message that goes out with a link. Pure, so it is easy to test.
String requestShareMessage({required String url, String? reason}) {
  final why = (reason == null || reason.isEmpty || reason == 'Other')
      ? ''
      : ' for ${reason.toLowerCase()}';
  return 'Pay my request$why on Azaman: $url';
}

class SplitSharesList extends StatelessWidget {
  const SplitSharesList({
    super.key,
    required this.people,
    required this.shares,
    required this.overridden,
    required this.onEdit,
  });

  final List<SendRecipient> people;

  /// What each person is asked, by lower-cased username; null when the
  /// amounts cannot be worked out yet (no amount, or the overrides do not
  /// fit the bill), shown as an em dash, never zero.
  final Map<String, double>? shares;
  final Set<String> overridden;
  final ValueChanged<SendRecipient> onEdit;

  @override
  Widget build(BuildContext context) {
    final skin = AzStageSkin.maybeOf(context);
    final ink = skin?.ink ?? Theme.of(context).colorScheme.onSurface;
    final muted = skin?.inkMuted ?? ink.withValues(alpha: 0.6);
    return Column(
      key: const ValueKey('split-shares'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final p in people)
          Builder(
            builder: (context) {
              final key = (p.username ?? '').toLowerCase();
              final amount = shares?[key];
              final custom = overridden.contains(key);
              return ScaleTap(
                key: ValueKey('split-share-$key'),
                onTap: () => onEdit(p),
                child: Semantics(
                  button: true,
                  label:
                      '${p.name}, ${amount == null ? 'amount unknown' : AzMoney.ghs(amount)}. Change amount.',
                  excludeSemantics: true,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 48,
                      maxWidth: 320,
                    ),
                    child: Row(
                      children: [
                        AzSquircleAvatar(
                          name: p.name,
                          url: p.avatarUrl,
                          size: 32,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AzText.body.copyWith(
                              color: ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          custom ? 'Custom' : 'Equal',
                          style: AzText.bodyS.copyWith(color: muted),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          amount == null ? '—' : AzMoney.ghs(amount),
                          style: AzText.body.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AzText.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Edits one person's amount. Returns the new amount, `0` to go back to the
/// equal share, or null when dismissed.
Future<double?> showShareAmountSheet(
  BuildContext context, {
  required String name,
  double? current,
}) {
  return showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ShareAmountSheet(name: name, current: current),
  );
}

class _ShareAmountSheet extends ConsumerStatefulWidget {
  const _ShareAmountSheet({required this.name, this.current});
  final String name;
  final double? current;

  @override
  ConsumerState<_ShareAmountSheet> createState() => _ShareAmountSheetState();
}

class _ShareAmountSheetState extends ConsumerState<_ShareAmountSheet> {
  late final TextEditingController _c = TextEditingController(
    text: widget.current == null ? '' : widget.current!.toStringAsFixed(2),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double? get _value {
    final v = double.tryParse(_c.text.trim());
    return (v == null || v <= 0) ? null : (v * 100).round() / 100;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final safe = MediaQuery.of(context).padding.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + safe),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'What does ${widget.name.split(' ').first} owe?',
              style: AzText.title.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('share-amount-field'),
              controller: _c,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
              ],
              onChanged: (_) => setState(() {}),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
              decoration: InputDecoration(
                prefixText: 'GH₵ ',
                filled: true,
                fillColor: colors.softSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: ScaleTap(
                    key: const ValueKey('share-amount-reset'),
                    onTap: () => Navigator.of(context).pop(0.0),
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: colors.divider, width: 1.4),
                      ),
                      child: Text(
                        'Equal share',
                        style: AzText.body.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ScaleTap(
                    key: const ValueKey('share-amount-save'),
                    onTap: _value == null
                        ? null
                        : () => Navigator.of(context).pop(_value),
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _value == null
                            ? colors.softSurface
                            : colors.textPrimary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Set amount',
                        style: AzText.body.copyWith(
                          color: _value == null
                              ? colors.textTertiary
                              : colors.surface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The link sheet: QR, link, reason chips, Copy and Share.
Future<void> showRequestLinkSheet(
  BuildContext context, {
  required String url,
  required String amountText,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RequestLinkSheet(url: url, amountText: amountText),
  );
}

class _RequestLinkSheet extends ConsumerStatefulWidget {
  const _RequestLinkSheet({required this.url, required this.amountText});
  final String url;
  final String amountText;

  @override
  ConsumerState<_RequestLinkSheet> createState() => _RequestLinkSheetState();
}

class _RequestLinkSheetState extends ConsumerState<_RequestLinkSheet> {
  String? _reason;
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final safe = MediaQuery.of(context).padding.bottom;
    return Container(
      key: const ValueKey('request-link-sheet'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 16 + safe),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Request link · ${widget.amountText}',
              textAlign: TextAlign.center,
              style: AzText.title.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(
              'Anyone with this link can pay you. It shows as paid only after '
              'Azaman confirms the payment.',
              textAlign: TextAlign.center,
              style: AzText.bodyS.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: 16),
            Center(
              child: Container(
                key: const ValueKey('request-link-qr'),
                width: 200,
                height: 200,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: Colors.white,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(48),
                    side: BorderSide(color: colors.divider, width: 0.6),
                  ),
                ),
                child: QrImageView(
                  data: widget.url,
                  size: 156,
                  padding: EdgeInsets.zero,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: Colors.black,
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: Colors.black,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(
              widget.url,
              key: const ValueKey('request-link-url'),
              textAlign: TextAlign.center,
              style: AzText.bodyS.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: 14),
            Text(
              'What is it for?',
              style: AzText.bodyS.copyWith(color: colors.textTertiary),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in kRequestReasons)
                  ScaleTap(
                    key: ValueKey('request-reason-$r'),
                    onTap: () => setState(() => _reason = _reason == r ? null : r),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: _reason == r
                            ? colors.textPrimary
                            : colors.softSurface,
                        shape: ContinuousRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                        ),
                      ),
                      child: Text(
                        r,
                        style: AzText.bodyS.copyWith(
                          fontWeight: FontWeight.w700,
                          color: _reason == r
                              ? colors.surface
                              : colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: ScaleTap(
                    key: const ValueKey('request-link-copy'),
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: widget.url));
                      AzamanHaptics.toggle();
                      if (mounted) setState(() => _copied = true);
                    },
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: colors.divider, width: 1.4),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            HugeIconsStroke.copy01,
                            size: 18,
                            color: colors.textPrimary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _copied ? 'Copied' : 'Copy link',
                            style: AzText.body.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ScaleTap(
                    key: const ValueKey('request-link-share'),
                    onTap: () => Share.share(
                      requestShareMessage(url: widget.url, reason: _reason),
                    ),
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.textPrimary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            HugeIconsStroke.share01,
                            size: 18,
                            color: colors.surface,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Share',
                            style: AzText.body.copyWith(
                              color: colors.surface,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
