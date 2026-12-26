// =============================================================================
// AZAMAN ID
//
// The one card that says who a person is on Azaman, the same shape for a
// customer, a staff member and a business owner (the hat only adds a tag, and
// for an owner a business block). Two tones, as Home and Settings are: the
// upper tone carries the identity and the Seal, the lower tone carries the
// Azaman number, the QR and the share buttons.
//
// Rules held here:
//   * every value is the server's; an unknown value reads "—", never 0;
//   * the Seal shows the server's identity-check status and nothing else, and
//     cannot be hidden;
//   * no balance, spend, trade volume or USDC appears anywhere on the card;
//   * the QR holds the Azaman number, so a handle rename cannot break a code;
//   * nothing flips before the server answers (the discoverable switch shows
//     the stored value and reads "Saving…" until the server confirms);
//   * squircle avatar, no glow, Hugeicons, 48dp targets, text that wraps.
// =============================================================================

import 'package:azaman/utils/person_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/azaman_id/azaman_id_hat.dart';
import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/azaman_id/azaman_id_seal.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/kyc_verification_screen.dart';
import 'package:azaman/screens/qr_scanner_screen.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/seal/az_seal.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/till_phone/till_bills.dart';

/// Hands text (a link) to the system share sheet. Tests replace it.
typedef AzamanIdShare = Future<void> Function(String text);

final azamanIdShareProvider = Provider<AzamanIdShare>(
  (ref) =>
      (text) => SharePlus.instance.share(ShareParams(text: text)),
);

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Oct 2025"; "—" when the date is unknown.
String azamanIdMemberSince(DateTime? d) {
  if (d == null) return '—';
  final l = d.toLocal();
  return '${_months[l.month - 1]} ${l.year}';
}

class AzamanIdScreen extends ConsumerStatefulWidget {
  const AzamanIdScreen({super.key});

  @override
  ConsumerState<AzamanIdScreen> createState() => _AzamanIdScreenState();
}

class _AzamanIdScreenState extends ConsumerState<AzamanIdScreen> {
  bool _saving = false;
  bool? _discoverableOverride;
  String? _saveError;

  Future<void> _reload() async {
    ref.invalidate(azamanIdProvider);
    ref.invalidate(azamanIdHatProvider);
    try {
      await ref.read(azamanIdProvider.future);
    } catch (_) {
      // The screen shows its own failed state.
    }
  }

  Future<void> _verify() async {
    await pushWithVerticalTransition(context, const KycVerificationScreen());
    if (mounted) await _reload();
  }

  Future<void> _setDiscoverable(bool next) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final stored = await ref
          .read(azamanIdRepositoryProvider)
          .setDiscoverable(next);
      if (!mounted) return;
      setState(() {
        _discoverableOverride = stored;
        _saving = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'Could not save. The setting was not changed.';
      });
    }
  }

  void _openShare(AzamanIdData data) {
    final number = normalizeAzamanNumber(data.azamanNumber);
    if (number == null) return;
    AzamanSheet.showWhisper<void>(
      context,
      builder: (_) => AzamanIdShareSheet(number: number),
    );
  }

  Future<void> _onSealAction(AzamanIdSeal? seal) async {
    switch (seal) {
      case null:
      case AzamanIdSeal.pending:
        await _reload();
      case AzamanIdSeal.unverified:
      case AzamanIdSeal.rejected:
        await _verify();
      case AzamanIdSeal.verified:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(azamanIdProvider);
    final data = async.asData?.value;
    return AzTwoToneFrame(
      title: 'Azaman ID',
      scrollKey: const ValueKey('azaman-id-scroll'),
      doodles: DoodlePage.home,
      onRefresh: _reload,
      actions: [
        if (data != null && normalizeAzamanNumber(data.azamanNumber) != null)
          AzFrameIconButton(
            key: const ValueKey('azaman-id-share-icon'),
            icon: HugeIconsStroke.share01,
            label: 'Share my Azaman ID',
            onTap: () => _openShare(data),
          ),
      ],
      upper: (context, tone) => async.when(
        loading: () => _Skeleton(tone: tone),
        error: (_, __) => _LoadFailed(tone: tone, onRetry: _reload),
        data: (d) => _Upper(tone: tone, data: d, onAction: _onSealAction),
      ),
      lower: (context, tone) => async.when(
        loading: () => const SizedBox(height: 240),
        error: (_, __) => const SizedBox.shrink(),
        data: (d) => _Lower(
          tone: tone,
          data: d,
          discoverable: _discoverableOverride ?? d.discoverable,
          saving: _saving,
          saveError: _saveError,
          onDiscoverable: _setDiscoverable,
          onShare: () => _openShare(d),
        ),
      ),
    );
  }
}

// ── Upper tone ───────────────────────────────────────────────────────────────

class _Upper extends ConsumerWidget {
  const _Upper({
    required this.tone,
    required this.data,
    required this.onAction,
  });
  final AzTwoTone tone;
  final AzamanIdData data;
  final Future<void> Function(AzamanIdSeal? seal) onAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = tone.upper;
    final hat = ref.watch(azamanIdHatProvider).asData?.value;
    final tier = azTierOf(context, ref);
    final variant = ref.watch(themeProvider).cardVariant;
    final accent = azSealAppAccent(variant);
    final name = data.name ?? '—';
    final known = PersonName.handle(data.username);
    final handle = known.isEmpty ? '—' : known;
    final copy = azamanIdSealCopy(data.seal);
    final sealWord = switch (data.seal) {
      AzamanIdSeal.verified => 'verified',
      AzamanIdSeal.pending => 'under review',
      AzamanIdSeal.rejected => 'verification not valid',
      AzamanIdSeal.unverified => 'not verified',
      null => 'verification unknown',
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: 'Azaman ID, $name, $handle, $sealWord',
            child: ExcludeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AzamanIdAvatar(
                    key: const ValueKey('azaman-id-avatar'),
                    url: data.avatarUrl,
                    name: data.name,
                    size: 84,
                    ink: c.textPrimary,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          key: const ValueKey('azaman-id-name'),
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          handle,
                          key: const ValueKey('azaman-id-handle'),
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (hat?.tag != null) ...[
                          const SizedBox(height: 8),
                          _HatTag(tone: tone, hat: hat!),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Container(
            key: const ValueKey('azaman-id-seal-row'),
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(
              color: tone.chipFill,
              shape: const ContinuousRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(56)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AzamanIdSealMark(
                      seal: data.seal,
                      accent: accent,
                      size: 56,
                      animate: tier == AzTier.full,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              copy.heading,
                              key: const ValueKey('azaman-id-seal-heading'),
                              style: TextStyle(
                                color: switch (data.seal) {
                                  AzamanIdSeal.verified => c.success,
                                  AzamanIdSeal.rejected => c.danger,
                                  AzamanIdSeal.pending => c.warning,
                                  _ => c.textPrimary,
                                },
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              copy.sentence,
                              key: const ValueKey('azaman-id-seal-sentence'),
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (copy.action != null) ...[
                  const SizedBox(height: 12),
                  _PillButton(
                    key: const ValueKey('azaman-id-seal-action'),
                    label: copy.action!,
                    fill: c.textPrimary,
                    ink: c.isDark ? Colors.black : Colors.white,
                    onTap: () => onAction(data.seal),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HatTag extends StatelessWidget {
  const _HatTag({required this.tone, required this.hat});
  final AzTwoTone tone;
  final AzamanIdHat hat;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    return Container(
      key: const ValueKey('azaman-id-hat-tag'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: ShapeDecoration(
        color: tone.chipFill,
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hat.onShift) ...[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: c.success,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              hat.tag!,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton({required this.tone});
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    Widget block(double w, double h, {double r = 12}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: tone.chipFill,
        borderRadius: BorderRadius.circular(r),
      ),
    );
    return Semantics(
      liveRegion: true,
      label: 'Loading your Azaman ID',
      child: ExcludeSemantics(
        child: Padding(
          key: const ValueKey('azaman-id-skeleton'),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  block(84, 84, r: 30),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(150, 20),
                      const SizedBox(height: 10),
                      block(100, 14),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 18),
              block(double.infinity, 92, r: 30),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.tone, required this.onRetry});
  final AzTwoTone tone;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final copy = azamanIdSealCopy(null);
    return Padding(
      key: const ValueKey('azaman-id-failed'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AzamanIdSealMark(
                seal: null,
                accent: Color(0xFF8A8F98),
                size: 56,
                animate: false,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        copy.heading,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        copy.sentence,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PillButton(
            key: const ValueKey('azaman-id-retry'),
            label: copy.action!,
            fill: c.textPrimary,
            ink: c.isDark ? Colors.black : Colors.white,
            onTap: onRetry,
          ),
        ],
      ),
    );
  }
}

// ── Lower tone ───────────────────────────────────────────────────────────────

class _Lower extends ConsumerWidget {
  const _Lower({
    required this.tone,
    required this.data,
    required this.discoverable,
    required this.saving,
    required this.saveError,
    required this.onDiscoverable,
    required this.onShare,
  });

  final AzTwoTone tone;
  final AzamanIdData data;
  final bool? discoverable;
  final bool saving;
  final String? saveError;
  final ValueChanged<bool> onDiscoverable;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = tone.lower;
    final hat = ref.watch(azamanIdHatProvider).asData?.value;
    final number = normalizeAzamanNumber(data.azamanNumber);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hat != null && hat.kind == AzamanIdHatKind.owner) ...[
            _BusinessBlock(tone: tone, hat: hat),
            const SizedBox(height: 12),
          ],
          _Card(
            tone: tone,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FieldRow(
                  tone: tone,
                  label: 'Azaman number',
                  value: formatAzamanNumber(data.azamanNumber),
                  valueKey: const ValueKey('azaman-id-number'),
                  tabular: true,
                  trailing: number == null
                      ? null
                      : _SmallIconButton(
                          key: const ValueKey('azaman-id-copy-number'),
                          icon: HugeIconsStroke.copy01,
                          label: 'Copy Azaman number',
                          ink: c.textPrimary,
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: number));
                            AzamanHaptics.selection();
                            ScaffoldMessenger.of(
                              context,
                            ).showSnackBar(azMessage('Number copied'));
                          },
                        ),
                ),
                const SizedBox(height: 12),
                _FieldRow(
                  tone: tone,
                  label: 'Member since',
                  value: azamanIdMemberSince(data.memberSince),
                  valueKey: const ValueKey('azaman-id-since'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Card(
            tone: tone,
            child: Column(
              children: [
                AzamanIdQr(number: number),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (number != null)
                      _PillButton(
                        key: const ValueKey('azaman-id-share'),
                        label: 'Share',
                        icon: HugeIconsStroke.share01,
                        fill: c.textPrimary,
                        ink: c.isDark ? Colors.black : Colors.white,
                        onTap: onShare,
                      ),
                    _PillButton(
                      key: const ValueKey('azaman-id-scan'),
                      label: 'Scan someone',
                      icon: HugeIconsStroke.qrCode01,
                      fill: c.textPrimary.withValues(alpha: 0.10),
                      ink: c.textPrimary,
                      onTap: () => pushWithVerticalTransition(
                        context,
                        const QrScannerScreen(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // This page's code only names them; the one for a till is another.
          ShowMyCode(
            ink: c.textPrimary,
            padding: const EdgeInsets.only(top: 12),
          ),
          if (discoverable != null) ...[
            const SizedBox(height: 12),
            _Card(
              tone: tone,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Find me by phone number',
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              saving
                                  ? 'Saving…'
                                  : (discoverable!
                                        ? 'On. People with your number can find you.'
                                        : 'Off. People cannot find you by number.'),
                              key: const ValueKey(
                                'azaman-id-discoverable-state',
                              ),
                              style: TextStyle(
                                color: tone.lowerSecondaryInk,
                                fontSize: 12,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        child: Center(
                          child: AzToggle(
                            key: const ValueKey('azaman-id-discoverable'),
                            value: discoverable!,
                            colors: c,
                            semanticLabel: 'Find me by phone number',
                            onChanged: saving ? (_) {} : onDiscoverable,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (saveError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      saveError!,
                      key: const ValueKey('azaman-id-save-error'),
                      style: TextStyle(color: c.danger, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Text(
            'Your Azaman ID shows who you are, never what you hold or spend.',
            key: const ValueKey('azaman-id-private-note'),
            style: TextStyle(
              color: tone.lowerSecondaryInk,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.tone, required this.child});
  final AzTwoTone tone;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: ShapeDecoration(
      color: tone.lowerCard,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(56)),
      ),
    ),
    child: child,
  );
}

class _FieldRow extends StatelessWidget {
  const _FieldRow({
    required this.tone,
    required this.label,
    required this.value,
    required this.valueKey,
    this.tabular = false,
    this.trailing,
  });
  final AzTwoTone tone;
  final String label;
  final String value;
  final Key valueKey;
  final bool tabular;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: tone.lowerSecondaryInk,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              _fitOneLine(
                tabular,
                Text(
                  value,
                  key: valueKey,
                  softWrap: !tabular,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: tabular ? 0.4 : 0,
                    fontFeatures: tabular
                        ? const [FontFeature.tabularFigures()]
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// An identifier is one unbroken line: it shrinks to fit rather than wrapping
/// a single digit onto a second line at large text sizes.
Widget _fitOneLine(bool oneLine, Widget child) => oneLine
    ? FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: child,
      )
    : child;

class _BusinessBlock extends StatelessWidget {
  const _BusinessBlock({required this.tone, required this.hat});
  final AzTwoTone tone;
  final AzamanIdHat hat;

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    final seal = switch (hat.businessVerified) {
      true => 'Business verified',
      false => 'Business not verified',
      null => 'Business check —',
    };
    return _Card(
      tone: tone,
      child: Row(
        key: const ValueKey('azaman-id-business'),
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: ShapeDecoration(
              color: c.textPrimary.withValues(alpha: 0.10),
              shape: const ContinuousRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(20)),
              ),
            ),
            child: Icon(
              HugeIconsStroke.store01,
              color: c.textPrimary,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hat.businessName ?? '—',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${hat.bizId ?? '—'} · $seal',
                  style: TextStyle(
                    color: tone.lowerSecondaryInk,
                    fontSize: 12,
                    height: 1.3,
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

// ── Pieces ───────────────────────────────────────────────────────────────────

/// The squircle avatar: the photo, or the first letter on a calm fill. Never a
/// stock face, never a circle.
class AzamanIdAvatar extends StatelessWidget {
  const AzamanIdAvatar({
    super.key,
    required this.url,
    required this.name,
    required this.size,
    required this.ink,
  });
  final String? url;
  final String? name;
  final double size;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    Widget initials() => ColoredBox(
      color: ink.withValues(alpha: 0.10),
      child: Center(
        child: Text(
          (name == null || name!.isEmpty)
              ? '—'
              : name!.substring(0, 1).toUpperCase(),
          style: TextStyle(
            color: ink,
            fontSize: size * 0.4,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
    return ClipPath(
      clipper: ShapeBorderClipper(
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(size * 0.36)),
        ),
      ),
      child: SizedBox(
        width: size,
        height: size,
        child: (url?.isNotEmpty ?? false)
            ? AzamanNetworkImage(
                imageUrl: url,
                width: size,
                height: size,
                fit: BoxFit.cover,
                placeholder: (_, __) => initials(),
                errorWidget: (_, __, ___) => initials(),
              )
            : initials(),
      ),
    );
  }
}

/// The QR code of an Azaman number, with the real three-tier mark at its
/// centre (drawn as a vector, not a picture). Error correction H keeps the
/// code readable under the mark. With no number there is no code.
class AzamanIdQr extends StatelessWidget {
  const AzamanIdQr({super.key, required this.number, this.size = 200});
  final String? number;
  final double size;

  /// What the code holds: the Azaman number as an `azaman://id/` payload.
  /// Null when there is no number.
  String? get payload => number == null ? null : azamanIdQrPayload(number!);

  @override
  Widget build(BuildContext context) {
    final n = number;
    if (n == null) {
      return SizedBox(
        key: const ValueKey('azaman-id-qr-missing'),
        height: size * 0.5,
        child: const Center(child: Text('—')),
      );
    }
    final payload = this.payload!;
    return Semantics(
      label: 'QR code for your Azaman number',
      image: true,
      child: ExcludeSemantics(
        child: Container(
          width: size + 24,
          height: size + 24,
          padding: const EdgeInsets.all(12),
          decoration: const ShapeDecoration(
            color: Colors.white,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(56)),
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              QrImageView(
                key: const ValueKey('azaman-id-qr'),
                data: payload,
                size: size,
                padding: EdgeInsets.zero,
                backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.H,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Color(0xFF141416),
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Color(0xFF141416),
                ),
              ),
              Container(
                width: size * 0.22,
                height: size * 0.22,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: AzLogoMark(
                  outlineColor: const Color(0xFF0A499E),
                  fillColor: const Color(0xFF0A499E),
                  fill1: 1,
                  fill2: 1,
                  fill3: 1,
                  size: Size.square(size * 0.15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    super.key,
    required this.label,
    required this.fill,
    required this.ink,
    required this.onTap,
    this.icon,
  });
  final String label;
  final Color fill;
  final Color ink;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: fill,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: ink, size: 18),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _SmallIconButton extends StatelessWidget {
  const _SmallIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.ink,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: InkResponse(
      onTap: onTap,
      radius: 26,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Icon(icon, color: ink, size: 22),
      ),
    ),
  );
}

// ── Share sheet ──────────────────────────────────────────────────────────────

/// The share sheet: the link on the website domain, with Share, Copy link and
/// Copy number. The link carries only the Azaman number.
class AzamanIdShareSheet extends ConsumerWidget {
  const AzamanIdShareSheet({super.key, required this.number});
  final String number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final c = tone.upper;
    final link = azamanIdShareLink(number);
    void copy(String text, String done) {
      Clipboard.setData(ClipboardData(text: text));
      AzamanHaptics.selection();
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).maybePop();
      messenger.showSnackBar(azMessage(done));
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Share your Azaman ID',
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            link,
            key: const ValueKey('azaman-id-share-link'),
            style: TextStyle(color: c.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _PillButton(
                key: const ValueKey('azaman-id-sheet-share'),
                label: 'Share link',
                icon: HugeIconsStroke.share01,
                fill: c.textPrimary,
                ink: c.isDark ? Colors.black : Colors.white,
                onTap: () async {
                  final share = ref.read(azamanIdShareProvider);
                  Navigator.of(context).maybePop();
                  await share(link);
                },
              ),
              _PillButton(
                key: const ValueKey('azaman-id-sheet-copy-link'),
                label: 'Copy link',
                icon: HugeIconsStroke.copy01,
                fill: c.textPrimary.withValues(alpha: 0.10),
                ink: c.textPrimary,
                onTap: () => copy(link, 'Link copied'),
              ),
              _PillButton(
                key: const ValueKey('azaman-id-sheet-copy-number'),
                label: 'Copy number',
                icon: HugeIconsStroke.copy01,
                fill: c.textPrimary.withValues(alpha: 0.10),
                ink: c.textPrimary,
                onTap: () => copy(number, 'Number copied'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
