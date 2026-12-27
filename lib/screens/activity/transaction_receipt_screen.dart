// =============================================================================
// TRANSACTION RECEIPT — one ledger record as a receipt.
//
// Upper tone: who, how much, and the state in plain words. Lower tone: a
// receipt on a card with a tear line and the Seal. The Seal confirms only
// what the server confirmed: COMPLETED shows the confirmed Seal, a pending
// record shows the waiting Seal, a failed one the failed Seal, and anything
// else shows no Seal at all. A figure the record does not carry prints "—".
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'package:azaman/models/currency_model.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/seal/az_seal.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class TransactionReceiptScreen extends ConsumerStatefulWidget {
  const TransactionReceiptScreen._({required this.entry, required this.owner});

  final String? owner;

  /// A receipt carries the actual record. Rebuilding the route after an
  /// account switch must never give the new member the old record.
  static Future<void> open(BuildContext context, ActivityEntry entry) {
    final owner = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(authProvider).user?.id;
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => Consumer(
          builder: (context, ref, _) {
            final current = ref.watch(
              authProvider.select((auth) => auth.user?.id),
            );
            if (current != owner) {
              return Scaffold(
                appBar: AppBar(),
                body: const Center(
                  child: Text('This receipt is no longer available.'),
                ),
              );
            }
            return MoneyRouteGuard(
              child: TransactionReceiptScreen._(entry: entry, owner: owner),
            );
          },
        ),
      ),
    );
  }

  final ActivityEntry entry;

  @override
  ConsumerState<TransactionReceiptScreen> createState() =>
      _TransactionReceiptScreenState();
}

class _TransactionReceiptScreenState
    extends ConsumerState<TransactionReceiptScreen> {
  bool _copied = false;
  String? _note;

  ActivityEntry get e => widget.entry;

  @override
  Widget build(BuildContext context) {
    final cediFirst = ref.watch(currencyProvider) == DisplayCurrency.ghs;
    final theme = ref.watch(themeProvider);
    final tier = azTierOf(context, ref);
    final accent = azSealAccent(store: null, variant: theme.cardVariant);
    return AzTwoToneFrame(
      title: 'Receipt',
      doodles: DoodlePage.bills,
      upper: (context, tone) =>
          _Hero(entry: e, tone: tone, cediFirst: cediFirst),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Column(
          children: [
            _Paper(
              entry: e,
              tone: tone,
              cediFirst: cediFirst,
              accent: accent,
              animateSeal: tier == AzTier.full,
              copied: _copied,
              onCopy: _copyRef,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _Action(
                    key: const ValueKey('receipt-share'),
                    icon: HugeIconsStroke.share01,
                    label: 'Share',
                    primary: true,
                    tone: tone,
                    onTap: _share,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Action(
                    key: const ValueKey('receipt-save'),
                    icon: HugeIconsStroke.file01,
                    label: 'Save PDF',
                    primary: false,
                    tone: tone,
                    onTap: _save,
                  ),
                ),
              ],
            ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _note!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tone.lowerSecondaryInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _copyRef() async {
    await Clipboard.setData(ClipboardData(text: e.reference));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  bool get _canExport =>
      mounted &&
      ref.read(moneyAccessProvider).canViewMoney &&
      ref.read(authProvider).user?.id == widget.owner;

  Future<File?> _pdfFile(Directory dir) async {
    if (!_canExport) return null;
    final doc = pw.Document();
    pw.Widget row(String l, String v) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(l, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.Text(v),
        ],
      ),
    );
    final when = e.record.createdAt.toLocal();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'AZAMAN',
              style: pw.TextStyle(fontSize: 28, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(
              'Transaction receipt',
              style: const pw.TextStyle(fontSize: 14),
            ),
            pw.Divider(height: 32),
            row('Type', e.typeLabel),
            row('Name', e.party ?? kActivityUnknown),
            row('Amount', cediLabel(e.ghs)),
            row('Fee', cediLabel(e.feeGhs)),
            row('Status', e.statusWord ?? 'Completed'),
            row('Reference', e.reference),
            row('Date', DateFormat('d MMM yyyy, HH:mm').format(when)),
            pw.SizedBox(height: 32),
            pw.Text(
              'Azaman  |  Ghana',
              style: const pw.TextStyle(fontSize: 10),
            ),
          ],
        ),
      ),
    );
    final name = e.reference.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final file = File('${dir.path}/azaman_receipt_$name.pdf');
    final bytes = await doc.save();
    if (!_canExport) return null;
    await file.writeAsBytes(bytes);
    return file;
  }

  Future<void> _share() async {
    try {
      final file = await _pdfFile(await getTemporaryDirectory());
      if (file == null || !_canExport) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'Azaman receipt ${e.reference}',
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _note = 'We could not share this receipt.');
    }
  }

  Future<void> _save() async {
    try {
      final file = await _pdfFile(await getApplicationDocumentsDirectory());
      if (file == null || !_canExport) return;
      await OpenFilex.open(file.path);
    } catch (_) {
      if (mounted) setState(() => _note = 'We could not save this receipt.');
    }
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.entry,
    required this.tone,
    required this.cediFirst,
  });

  final ActivityEntry entry;
  final AzTwoTone tone;
  final bool cediFirst;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final word = entry.statusWord;
    final failed = entry.status == ActivityStatus.failed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        children: [
          ActivityAvatar(entry: entry, colors: c, size: 76),
          const SizedBox(height: 14),
          Text(
            entry.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            entry.outbound ? 'You sent' : 'You received',
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              entry.amountText(cediFirst: cediFirst),
              style:
                  AzText.money(
                    failed ? c.textSecondary : c.textPrimary,
                    size: 46,
                    weight: FontWeight.w600,
                    tracking: -1,
                    height: 1.1,
                  ).copyWith(
                    decoration: failed ? TextDecoration.lineThrough : null,
                  ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: ShapeDecoration(
              color: switch (entry.status) {
                ActivityStatus.completed => c.success.withValues(alpha: 0.14),
                ActivityStatus.failed => c.danger.withValues(alpha: 0.14),
                _ => tone.chipFill,
              },
              shape: activitySquircle(32),
            ),
            child: Text(
              word ?? 'Completed',
              style: TextStyle(
                color: switch (entry.status) {
                  ActivityStatus.completed => c.success,
                  ActivityStatus.failed => c.danger,
                  _ => c.textPrimary,
                },
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Paper extends StatelessWidget {
  const _Paper({
    required this.entry,
    required this.tone,
    required this.cediFirst,
    required this.accent,
    required this.animateSeal,
    required this.copied,
    required this.onCopy,
  });

  final ActivityEntry entry;
  final AzTwoTone tone;
  final bool cediFirst;
  final Color accent;
  final bool animateSeal;
  final bool copied;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final lower = tone.lower;
    final r = entry.record;
    final when = r.createdAt.toLocal();
    final sealState = switch (entry.status) {
      ActivityStatus.completed => AzSealState.confirmed,
      ActivityStatus.pending => AzSealState.waiting,
      ActivityStatus.failed => AzSealState.failed,
      ActivityStatus.other => null,
    };
    final sealLine = switch (entry.status) {
      ActivityStatus.completed => 'Confirmed by Azaman',
      ActivityStatus.pending => 'Waiting for confirmation',
      ActivityStatus.failed => 'This did not go through',
      ActivityStatus.other => null,
    };
    final rows = <(String, String)>[
      ('Type', entry.typeLabel),
      if (entry.party != null) (entry.outbound ? 'To' : 'From', entry.party!),
      if (r.provider.isNotEmpty) ('Method', r.provider),
      ('Date', DateFormat('d MMM yyyy').format(when)),
      ('Time', DateFormat('HH:mm').format(when)),
      ('Fee', cediLabel(entry.feeGhs)),
      (
        cediFirst ? 'Dollar value' : 'Cedi value',
        entry.altAmountText(cediFirst: cediFirst),
      ),
      if (r.rateAtInitiation > 0)
        (
          'Rate used',
          '1 USDC = GH\u{20B5} ${r.rateAtInitiation.toStringAsFixed(2)}',
        ),
    ];
    return Container(
      decoration: ShapeDecoration(
        color: tone.lowerCard,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(52),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 6),
            child: Column(
              children: [
                for (final (l, v) in rows)
                  _Line(label: l, value: v, tone: tone),
                _Line(
                  label: 'Reference',
                  value: entry.reference,
                  tone: tone,
                  trailing: Semantics(
                    button: true,
                    label: copied ? 'Copied' : 'Copy reference',
                    excludeSemantics: true,
                    child: ScaleTap(
                      onTap: onCopy,
                      child: SizedBox(
                        width: 48,
                        height: 40,
                        child: Icon(
                          copied
                              ? HugeIconsStroke.checkmarkCircle02
                              : HugeIconsStroke.copy01,
                          size: 18,
                          color: copied ? lower.success : lower.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          ReceiptTearLine(tone: tone),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 26),
            child: Column(
              children: [
                if (sealState != null)
                  AzSeal(
                    key: const ValueKey('receipt-seal'),
                    state: sealState,
                    accent: accent,
                    size: 96,
                    animate: animateSeal,
                  ),
                if (sealLine != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    sealLine,
                    style: TextStyle(
                      color: lower.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  'Keep this for your records.',
                  style: TextStyle(
                    color: tone.lowerSecondaryInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.value,
    required this.tone,
    this.trailing,
  });

  final String label;
  final String value;
  final AzTwoTone tone;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              color: tone.lowerSecondaryInk,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AzText.money(
                tone.lower.textPrimary,
                size: 15,
                weight: FontWeight.w600,
                tracking: 0,
                height: 1.3,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A dashed line with a notch bitten out of each side, like a torn receipt.
/// Shared with the ticket detail page.
class ReceiptTearLine extends StatelessWidget {
  const ReceiptTearLine({super.key, required this.tone});
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 28,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: -14, top: 0, child: _Notch(color: tone.lowerFill)),
          Positioned(right: -14, top: 0, child: _Notch(color: tone.lowerFill)),
          Positioned.fill(
            left: 22,
            right: 22,
            child: LayoutBuilder(
              builder: (_, box) {
                final n = (box.maxWidth / 10).floor();
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < n; i++)
                      Center(
                        child: Container(
                          width: 5,
                          height: 1.5,
                          color: tone.lowerTrack,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Notch extends StatelessWidget {
  const _Notch({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 28,
    height: 28,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _Action extends StatelessWidget {
  const _Action({
    super.key,
    required this.icon,
    required this.label,
    required this.primary,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool primary;
  final AzTwoTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lower = tone.lower;
    final fill = primary ? lower.textPrimary : tone.lowerCard;
    final ink = primary ? tone.lowerFill : lower.textPrimary;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          height: 52,
          decoration: ShapeDecoration(color: fill, shape: activitySquircle(52)),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: ink),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
