// =============================================================================
// AZAMAN — STORE REWARDS: THE REDEEM CODE
//
// Opens one voucher as a big code and QR that the till scans or types. The
// code comes from the server (POST /store-rewards/me/grants/:id/code), is
// short-lived, and is shown here only; the app never stores it or makes one up.
//
// Honesty:
//   * "Used" is shown only after the server's own list says the voucher is
//     redeemed; until then the screen says it is waiting for the till;
//   * a code that has run out says so and offers a fresh one;
//   * a refusal (voucher expired, cancelled, already used) shows the server's
//     words, an offline phone says it is offline.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/rewards/rewards_text.dart';
import 'package:azaman/rewards/rewards_widgets.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_loading.dart';

class VoucherCodeScreen extends ConsumerStatefulWidget {
  const VoucherCodeScreen({
    super.key,
    required this.voucher,
    this.clock = DateTime.now,
    this.pollEvery = const Duration(seconds: 6),
  });

  final Voucher voucher;
  final DateTime Function() clock;

  /// How often the screen asks the server whether the till has used the
  /// voucher.
  final Duration pollEvery;

  @override
  ConsumerState<VoucherCodeScreen> createState() => _VoucherCodeScreenState();
}

class _VoucherCodeScreenState extends ConsumerState<VoucherCodeScreen> {
  VoucherCode? _code;
  Object? _error;
  bool _loading = true;

  /// The server's latest word on this voucher (from the wallet list).
  String? _serverStatus;

  Timer? _tick;
  DateTime _lastPoll = DateTime.fromMillisecondsSinceEpoch(0);
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    _lastPoll = widget.clock();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    _fetch();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final code = await ref
          .read(storeRewardsRepositoryProvider)
          .requestCode(widget.voucher.id);
      if (!mounted) return;
      setState(() {
        _code = code;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _code = null;
        _error = e;
        _loading = false;
      });
    }
  }

  void _onTick() {
    if (!mounted) return;
    final now = widget.clock();
    if (_serverStatus == null &&
        !_polling &&
        now.difference(_lastPoll) >= widget.pollEvery) {
      _lastPoll = now;
      unawaited(_poll());
    }
    // Repaint for the code's own expiry.
    setState(() {});
  }

  Future<void> _poll() async {
    _polling = true;
    try {
      final all = await ref.read(storeRewardsRepositoryProvider).grants();
      if (!mounted) return;
      for (final v in all) {
        if (v.id != widget.voucher.id) continue;
        if (v.status != null && v.status != 'AVAILABLE') {
          setState(() => _serverStatus = v.status);
        }
      }
    } catch (_) {
      // Offline or refused: the screen keeps saying it is waiting. It never
      // guesses that the voucher was used.
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.voucher;
    return AzTwoToneFrame(
      title: 'Your code',
      scrollKey: const ValueKey('voucher-code-scroll'),
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Row(
          children: [
            RewardsAvatar(name: v.businessName, tone: tone, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.businessName ?? kUnknown,
                    style: AzText.label.copyWith(
                      color: tone.upper.textSecondary,
                    ),
                  ),
                  Text(
                    v.reward?.title ?? kUnknown,
                    style: AzText.titleL.copyWith(
                      color: tone.upper.textPrimary,
                    ),
                  ),
                  if (voucherCondition(v.reward) != null)
                    Text(
                      voucherCondition(v.reward)!,
                      style: AzText.body.copyWith(
                        color: tone.upper.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: _body(tone),
      ),
    );
  }

  Widget _body(AzTwoTone tone) {
    final status = _serverStatus;
    if (status == 'REDEEMED') {
      return RewardsStatePanel(
        tone: tone,
        icon: HugeIconsStroke.checkmarkCircle02,
        title: 'Used',
        body: 'The store confirmed this voucher. It is in your used vouchers.',
        actionLabel: 'Done',
        onAction: () => Navigator.of(context).maybePop(),
      );
    }
    if (status == 'EXPIRED' || status == 'REVOKED') {
      return RewardsStatePanel(
        tone: tone,
        icon: HugeIconsStroke.alert02,
        title: status == 'EXPIRED'
            ? 'This voucher has expired'
            : 'This voucher was cancelled',
        body: 'It can no longer be used.',
        actionLabel: 'Done',
        onAction: () => Navigator.of(context).maybePop(),
      );
    }
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: AzLoadingRows(rows: 3),
      );
    }
    final error = _error;
    if (error != null) {
      return _errorPanel(error, tone);
    }
    final code = _code;
    if (code == null) return const SizedBox.shrink();
    final now = widget.clock();
    final expired = !code.codeExpiresAt.isAfter(now);
    if (expired) {
      return RewardsStatePanel(
        tone: tone,
        icon: HugeIconsStroke.clock01,
        title: 'This code has run out',
        body:
            'Codes only last a few minutes. Get a new one when you are at the till.',
        actionLabel: 'Get a new code',
        onAction: _fetch,
      );
    }
    final left = code.codeExpiresAt.difference(now);
    final mm = left.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = left.inSeconds.remainder(60).toString().padLeft(2, '0');
    return RewardsCard(
      tone: tone,
      child: Column(
        children: [
          Container(
            key: const ValueKey('voucher-qr'),
            padding: const EdgeInsets.all(16),
            decoration: ShapeDecoration(
              color: Colors.white,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(32),
              ),
            ),
            child: QrImageView(
              data: code.code,
              version: QrVersions.auto,
              size: 232,
              padding: EdgeInsets.zero,
              backgroundColor: Colors.white,
              semanticsLabel: 'Redeem code for the till',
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
          const SizedBox(height: 16),
          Semantics(
            label: 'Code ${code.code.split('').join(' ')}',
            child: ExcludeSemantics(
              child: Text(
                groupCode(code.code),
                key: const ValueKey('voucher-code-text'),
                textAlign: TextAlign.center,
                style: AzText.display.copyWith(
                  color: tone.lowerInk,
                  letterSpacing: 4,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Code valid for $mm:$ss (until ${timeText(code.codeExpiresAt)})',
            key: const ValueKey('voucher-code-expiry'),
            textAlign: TextAlign.center,
            style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
          ),
          const SizedBox(height: 4),
          Text(
            'Voucher ${validity(widget.voucher).toLowerCase()}',
            textAlign: TextAlign.center,
            style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                HugeIconsStroke.loading03,
                size: 16,
                color: tone.lowerSecondaryInk,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Waiting for the till. This changes to Used only when the store confirms.',
                  key: const ValueKey('voucher-waiting'),
                  style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _errorPanel(Object error, AzTwoTone tone) {
    if (error is RewardsOffline) {
      return RewardsStatePanel(
        tone: tone,
        icon: HugeIconsStroke.wifiDisconnected01,
        title: 'You are offline',
        body: 'A code can only be made while you are connected.',
        actionLabel: 'Try again',
        onAction: _fetch,
      );
    }
    if (error is RewardsNotAvailable) {
      return RewardsStatePanel(
        tone: tone,
        icon: HugeIconsStroke.clock01,
        title: 'Codes are not available yet',
        body: 'This will work as soon as rewards are switched on.',
      );
    }
    final refused = error is RewardsRefused ? error : null;
    final settled =
        refused != null &&
        const {
          'VOUCHER_EXPIRED',
          'VOUCHER_REDEEMED',
          'VOUCHER_REVOKED',
          'VOUCHER_UNAVAILABLE',
          'GRANT_NOT_FOUND',
        }.contains(refused.code);
    return RewardsStatePanel(
      tone: tone,
      icon: HugeIconsStroke.alert02,
      title: 'No code this time',
      body: refused?.message ?? 'Something went wrong.',
      actionLabel: settled ? null : 'Try again',
      onAction: settled ? null : _fetch,
    );
  }
}
