// =============================================================================
// AZAMAN — RECEIVE
//
// Receive owns the destination: Fiat (the member's Azaman ID, as a QR and a
// number) or Crypto (Polygon). Asking for a set amount is the Pay screen's
// Request mode: the Request pill below opens it, so there is one request
// composer in the app (big cedi amount, keypad, one or several people, a
// request link with a QR). The pending list is one tap away in the corner.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';
import 'package:azaman/widgets/pull_down_dismissible_surface.dart';
import 'package:azaman/widgets/send/send_party.dart' show AzSquircleAvatar;
import 'package:azaman/screens/deposit_screen.dart' show CryptoReceivePanel;
import 'package:azaman/widgets/az_message.dart';

enum _ReceiveTab { fiat, crypto }

class ReceiveScreen extends ConsumerStatefulWidget {
  const ReceiveScreen({super.key, this.skyPhaseForCaptures = 0});

  /// Kept for old callers and captures; the stage no longer drifts.
  final double skyPhaseForCaptures;

  @override
  ConsumerState<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends ConsumerState<ReceiveScreen> {
  _ReceiveTab _tab = _ReceiveTab.fiat;

  void _closeSurface() {
    AzamanHaptics.navigation();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AzRoutes.shell);
    }
  }

  void _selectTab(_ReceiveTab next) {
    if (next == _tab) return;
    AzamanHaptics.toggle();
    setState(() => _tab = next);
  }

  void _copyAzamanId(String azamanId) {
    if (azamanId.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: azamanId));
    AzamanHaptics.confirm();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(azMessage('Azaman ID copied'));
  }

  /// Asking for a set amount is the Pay screen's Request mode.
  void _openRequest() {
    AzamanHaptics.nav();
    context.push(AzRoutes.send(mode: 'request'));
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final azamanId = user?.azamanId?.trim() ?? '';
    final baseColors = ref.watch(themeProvider).colors;
    final colors = AzStageSkin.adapt(baseColors, AzMoneyMood.receive);

    return Scaffold(
      backgroundColor: baseColors.surface,
      body: AzMoneyStage(
        mood: AzMoneyMood.receive,
        skyPhase: widget.skyPhaseForCaptures,
        child: SafeArea(
          bottom: false,
          child: PullDownDismissibleSurface(
            onDismiss: _closeSurface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Fiat | Crypto is the stage's context pill, between the
                // close and the payment-requests corner buttons.
                _ReceiveHeader(
                  colors: colors,
                  onClose: _closeSurface,
                  onOpenRequests: () => context.push(AzRoutes.paymentRequests),
                  center: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: colors.softSurface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: colors.divider, width: 0.6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ReceiveTabButton(
                          label: 'Fiat',
                          selected: _tab == _ReceiveTab.fiat,
                          colors: colors,
                          onTap: () => _selectTab(_ReceiveTab.fiat),
                        ),
                        _ReceiveTabButton(
                          label: 'Crypto',
                          selected: _tab == _ReceiveTab.crypto,
                          colors: colors,
                          onTap: () => _selectTab(_ReceiveTab.crypto),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Text(
                    'Receive',
                    style: AzStageType.stageTitle(colors.textSecondary),
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: _tab == _ReceiveTab.crypto
                      ? const CryptoReceivePanel()
                      : Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AzSpace.lg,
                          ),
                          child: Column(
                            children: [
                              Expanded(
                                child: _buildReceiveDetails(colors, azamanId),
                              ),
                              // One request composer in the app: the Pay
                              // screen's Request mode.
                              Padding(
                                padding: EdgeInsets.only(
                                  top: AzSpace.sm,
                                  bottom: AzSpace.md +
                                      MediaQuery.of(context).padding.bottom,
                                ),
                                child: AzStagePrimaryButton(
                                  key: const ValueKey('receive-request-toggle'),
                                  label: 'Request an amount',
                                  semanticsLabel: 'Open Request section',
                                  onTap: _openRequest,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReceiveDetails(AzamanColors colors, String azamanId) {
    final idAvailable = azamanId.isNotEmpty;
    final user = ref.watch(authProvider).user;
    final handle = user?.username.trim() ?? '';
    // The one card a member shows: who they are, the code, the number.
    // Squircle, two tones only: the white tile is the QR's own paper.
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        top: AzSpace.md,
        bottom: AzSpace.md + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          AzSquircleAvatar(
            name: handle.isEmpty ? 'You' : handle,
            url: user?.profilePictureUrl,
            size: 72,
          ),
          const SizedBox(height: 10),
          Text(
            handle.isEmpty ? 'Your Azaman ID' : '@$handle',
            key: const ValueKey('receive-handle'),
            style: AzText.title.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            'Show this code to get paid',
            style: AzText.bodyS.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AzSpace.lg),
          Container(
            key: const ValueKey('receive-qr-tile'),
            width: 220,
            height: 220,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: Colors.white,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(56),
                side: BorderSide(color: colors.divider, width: 0.6),
              ),
            ),
            child: idAvailable
                ? QrImageView(
                    data: azamanId,
                    version: QrVersions.auto,
                    size: 176,
                    padding: EdgeInsets.zero,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Colors.black,
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Colors.black,
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(AzSpace.lg),
                    child: Text(
                      'Your Azaman ID is not available yet.',
                      style: AzText.body.copyWith(color: Colors.black54),
                      textAlign: TextAlign.center,
                    ),
                  ),
          ),
          const SizedBox(height: AzSpace.md),
          SelectableText(
            idAvailable ? azamanId : '—',
            style: AzText.title.copyWith(
              color: colors.textPrimary,
              fontFeatures: AzText.tabular,
            ),
          ),
          const SizedBox(height: AzSpace.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _ReceiveAction(
                key: const ValueKey('receive-copy'),
                icon: HugeIconsStroke.copy01,
                label: 'Copy ID',
                colors: colors,
                onTap: idAvailable ? () => _copyAzamanId(azamanId) : null,
              ),
              const SizedBox(width: AzSpace.md),
              _ReceiveAction(
                key: const ValueKey('receive-share'),
                icon: HugeIconsStroke.share01,
                label: 'Share',
                colors: colors,
                onTap: idAvailable
                    ? () => Share.share('Pay me on Azaman: $azamanId')
                    : null,
              ),
            ],
          ),
          const SizedBox(height: AzSpace.md),
          Text(
            'For a set amount, tap Request an amount.',
            style: AzText.bodyS.copyWith(color: colors.textTertiary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ReceiveHeader extends StatelessWidget {
  const _ReceiveHeader({
    required this.colors,
    required this.onClose,
    required this.onOpenRequests,
    required this.center,
  });

  final AzamanColors colors;
  final VoidCallback onClose;
  final VoidCallback onOpenRequests;
  final Widget center;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          AzStageRoundButton(
            icon: HugeIconsStroke.cancel01,
            onTap: onClose,
            semanticsLabel: 'Close Receive',
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Center(
              child: FittedBox(fit: BoxFit.scaleDown, child: center),
            ),
          ),
          const SizedBox(width: 10),
          Tooltip(
            message: 'Payment requests',
            child: AzStageRoundButton(
              icon: HugeIconsStroke.invoice01,
              onTap: onOpenRequests,
              semanticsLabel: 'Payment requests',
            ),
          ),
        ],
      ),
    );
  }
}

class _ReceiveTabButton extends StatelessWidget {
  const _ReceiveTabButton({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // A segment of the glass pill: the chosen rail is filled with the
    // sky's ink.
    return Semantics(
      button: true,
      selected: selected,
      label: '$label receive tab',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: MotionTokens.control,
          curve: MotionTokens.enter,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? colors.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: AzText.body.copyWith(
              color: selected ? colors.onAccent : colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReceiveAction extends StatelessWidget {
  const _ReceiveAction({
    super.key,
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final AzamanColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: ShapeDecoration(
            color: colors.softSurface,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: enabled ? colors.textPrimary : colors.textTertiary,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: AzText.body.copyWith(
                  color: enabled ? colors.textPrimary : colors.textTertiary,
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
