// =============================================================================
// AZAMAN — WALLET CARD SELECTOR (PRESS AND HOLD)
//
// The card comes OUT of the wallet: a deliberate press-and-hold on the Home
// balance card lifts it, dims the screen behind it and lays the three
// card identities out side by side at EXACTLY the size the card has on Home
// (never enlarged, never shrunken to squeeze two full cards into a row).
//
// WHAT THIS SCREEN OWNS
//   • the lift: a rect tween from the card's real on-screen position to the
//     selector's resting position, so the card visibly leaves the wallet;
//   • the dimmed Home behind it (a single scrim);
//   • horizontal paging across Blue / Green / Dark with the neighbouring
//     card peeking from the right;
//   • Apply (commits the card AND the app accent through ONE provider call)
//     and Cancel/Back/outside-tap (discards the preview completely).
//
// WHAT IT DOES NOT OWN: the theme. Nothing here touches ThemeProvider until
// Apply is pressed, so a preview can never leak into the live app.
//
// Motion: one restrained 340ms lift, no idle pulsing, no particles. Reduced
// motion lands the whole transition on its first frame.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/theme/wallet_material.dart';
import 'package:azaman/widgets/home/wallet_pocket_surface.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_crate.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/home/azaman_card_face.dart';
import 'package:azaman/widgets/home/balance_card_pair.dart'
    show BalanceCardGeometry;

/// The wallet pouch as it is on Home (the tucked pouch, mouth to base), so
/// the selector shows the wallet at its real size, never as a thumbnail.
const double kSelectorPouchHeight = 150;

/// Gap between the card pager and the wallet pager.
const double kSelectorStackGap = 14;

/// Height kept for the label, state line and the Cancel/Apply row.
const double kSelectorActionsHeight = 132;

/// Where the selector's card sits: horizontally centred, with the wallet
/// pager directly under it and the actions below, the whole stack centred
/// in the space above the actions.
Rect balanceCardSelectorTargetRect(
  Size viewport,
  double cardWidth,
  double cardHeight,
) {
  final stack = cardHeight + kSelectorStackGap + kSelectorPouchHeight;
  final free = viewport.height - kSelectorActionsHeight - stack;
  final top = (free * 0.5).clamp(viewport.height * 0.05, viewport.height * 0.4);
  return Rect.fromLTWH(
    (viewport.width - cardWidth) / 2,
    top,
    cardWidth,
    cardHeight,
  );
}

/// Opens the wallet selector over the current route. [originRect] is the
/// card's rect in GLOBAL coordinates, measured by the caller, so the lift
/// starts from exactly where the card is.
Future<BalanceCardVariant?> showBalanceCardSelector(
  BuildContext context, {
  required BalanceCardVariant current,
  required Rect originRect,
}) {
  return Navigator.of(context).push<BalanceCardVariant>(
    PageRouteBuilder<BalanceCardVariant>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, animation, secondaryAnimation) => Material(
        type: MaterialType.transparency,
        child: BalanceCardSelector(current: current, originRect: originRect),
      ),
    ),
  );
}

class BalanceCardSelector extends ConsumerStatefulWidget {
  const BalanceCardSelector({
    super.key,
    required this.current,
    required this.originRect,
  });

  final BalanceCardVariant current;
  final Rect originRect;

  @override
  ConsumerState<BalanceCardSelector> createState() =>
      _BalanceCardSelectorState();
}

class _BalanceCardSelectorState extends ConsumerState<BalanceCardSelector>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _lift;
  late final AzCrateController _pages;
  late final PageController _materials;
  late BalanceCardVariant _preview;
  late int _previewIndex;
  late final WalletMaterial _currentMaterial;
  late WalletMaterial _material;
  bool _applying = false;

  bool get _cardChanged => _preview != widget.current;
  bool get _materialChanged => _material != _currentMaterial;

  @override
  void initState() {
    super.initState();
    _preview = widget.current;
    _previewIndex = BalanceCardVariant.values.indexOf(widget.current);
    _currentMaterial = ref.read(themeProvider).walletMaterial;
    _material = _currentMaterial;
    _materials = PageController(
      initialPage: WalletMaterial.values.indexOf(_currentMaterial),
      viewportFraction: 0.90,
    );
    _ctrl = AnimationController(vsync: this, duration: MotionTokens.spatial);
    _lift = CurvedAnimation(parent: _ctrl, curve: MotionTokens.symmetric);
    _pages = AzCrateController(
      initialIndex: _previewIndex,
      // Below 1 so the neighbouring card's edge peeks in at full card size.
      viewportFraction: 0.90,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.value = 1;
    } else if (_ctrl.value == 0) {
      _ctrl.forward();
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _materials.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  // The crate gives the selection click itself.
  void _onPageChanged(int index, BalanceCardVariant v) {
    if (v == _preview) return;
    setState(() => _preview = v);
  }

  Future<void> _chooseTheme() async {
    final selected = await showModalBottomSheet<BalanceCardVariant>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheet).height * .72,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Wallet and app theme',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                ),
              ),
              Expanded(
                child: GridView.extent(
                  maxCrossAxisExtent: 230,
                  mainAxisExtent: 134,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 8,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  children: [
                    for (final v in [
                      ...BalanceCardVariant.values.skip(5),
                      ...BalanceCardVariant.values.take(5),
                    ])
                      Semantics(
                        button: true,
                        selected: v == _preview,
                        label: v.label,
                        excludeSemantics: true,
                        child: InkWell(
                          key: ValueKey('theme-choice-${v.name}'),
                          onTap: () => Navigator.pop(sheet, v),
                          child: Column(
                            children: [
                              Expanded(
                                child: AzamanCardSurface(
                                  variant: v,
                                  radius: 15,
                                  showChip: false,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                ),
                                child: Text(
                                  v.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: v == _preview
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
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
    if (!mounted || selected == null) return;
    _pages.jumpTo(selected.index);
    _onPageChanged(selected.index, selected);
  }

  void _onMaterialChanged(int index) {
    final m = WalletMaterial.values[index];
    if (m == _material) return;
    setState(() => _material = m);
    AzamanHaptics.selection();
  }

  String get _applyLabel {
    if (_cardChanged && _materialChanged) return 'Apply card and wallet';
    if (_materialChanged) return 'Apply wallet';
    return 'Apply card';
  }

  Future<void> _apply() async {
    if (_applying) return;
    setState(() => _applying = true);
    AzamanHaptics.commit();
    // ONE commit point: the card face, the app accent and the wallet
    // material change together.
    await ref
        .read(themeProvider)
        .applyWalletLook(card: _preview, material: _material);
    if (!mounted) return;
    Navigator.of(context).pop(_preview);
  }

  void _cancel() {
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final cardWidth = (size.width - 32).clamp(0.0, 460.0);
    const cardHeight = BalanceCardGeometry.height;
    final target = balanceCardSelectorTargetRect(size, cardWidth, cardHeight);
    final dark = Theme.of(context).brightness == Brightness.dark;

    return PopScope(
      // Android Back discards the preview: nothing was committed.
      onPopInvokedWithResult: (didPop, _) {},
      child: Stack(
        key: const ValueKey('balance-card-selector'),
        children: [
          // ── THE HOME, SOFTENED ────────────────────────────────────────
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _cancel,
              child: FadeTransition(
                opacity: _lift,
                child: ColoredBox(
                  key: const ValueKey('wallet-selector-scrim'),
                  color: (dark ? Colors.black : const Color(0xFF0B1220))
                      .withValues(alpha: .88),
                ),
              ),
            ),
          ),
          // ── THE CARDS ─────────────────────────────────────────────────
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _lift,
              builder: (context, _) {
                final t = _lift.value;
                final rect = Rect.lerp(widget.originRect, target, t)!;
                return Stack(
                  children: [
                    // The pager is revealed only once the lift has mostly
                    // landed, so users never see two cards at once while the
                    // card is in flight between wallet and selector.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: target.top,
                      height: cardHeight,
                      child: Opacity(
                        opacity: t,
                        // Flipping through skins: the side cards lean away
                        // and the swipe springs onto the nearest one with a
                        // click. Apply still commits; tapping a card only
                        // brings it to the centre.
                        child: AzCrate<BalanceCardVariant>(
                          key: const ValueKey('balance-card-selector-pager'),
                          controller: _pages,
                          items: BalanceCardVariant.values,
                          height: cardHeight,
                          maxTilt: 0.32,
                          clearOnSelect: false,
                          onFocusChanged: _onPageChanged,
                          semanticLabelOf: (v) => '${v.label} card',
                          itemBuilder: (context, variant, state) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: SizedBox(
                              width: rect.width * 0.9,
                              height: cardHeight,
                              child: _SelectorCard(
                                key: ValueKey(
                                  'balance-card-selector-card-${variant.name}',
                                ),
                                variant: variant,
                                isPreview: variant == _preview,
                                isApplied: variant == widget.current,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // The second swipe: the wallet itself, at the size it has
                    // on Home, directly under the card. Each page is the real
                    // pouch painter, so the preview is exactly what Home draws.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: target.bottom + kSelectorStackGap + (1 - t) * 36,
                      height: kSelectorPouchHeight,
                      child: Opacity(
                        opacity: t,
                        child: Semantics(
                          label: 'Wallet',
                          value: _material.label,
                          hint: 'Swipe to change what the wallet is made of',
                          child: PageView.builder(
                            key: const ValueKey('wallet-material-pager'),
                            controller: _materials,
                            itemCount: WalletMaterial.values.length,
                            onPageChanged: _onMaterialChanged,
                            physics: MediaQuery.disableAnimationsOf(context)
                                ? const NeverScrollableScrollPhysics()
                                : const PageScrollPhysics(),
                            itemBuilder: (context, index) {
                              final m = WalletMaterial.values[index];
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Center(
                                  child: SizedBox(
                                    width: rect.width * 0.9,
                                    height: kSelectorPouchHeight,
                                    child: _WalletPage(
                                      key: ValueKey(
                                        'wallet-material-${m.name}',
                                      ),
                                      material: m,
                                      dark: dark,
                                      isPreview: m == _material,
                                      isApplied: m == _currentMaterial,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          // ── ACTIONS ───────────────────────────────────────────────────
          Positioned(
            left: 24,
            right: 24,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: FadeTransition(
                opacity: _lift,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${_preview.label} · ${_material.label}',
                      key: const ValueKey('balance-card-selector-label'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      !_cardChanged && !_materialChanged
                          ? 'This look is applied'
                          : 'Preview · not applied yet',
                      key: const ValueKey('balance-card-selector-state'),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.66),
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: TextButton(
                              key: const ValueKey('balance-card-cancel'),
                              onPressed: _applying ? null : _cancel,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white.withValues(
                                  alpha: 0.86,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.22),
                                  ),
                                ),
                              ),
                              child: const Text(
                                'Cancel',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: SizedBox(
                            height: 52,
                            child: FilledButton(
                              key: const ValueKey('balance-card-apply'),
                              onPressed: _applying ? null : _apply,
                              style: FilledButton.styleFrom(
                                backgroundColor: brandAccentFor(
                                  _preview,
                                  dark,
                                ).accent,
                                foregroundColor: brandAccentFor(
                                  _preview,
                                  dark,
                                ).onAccent,
                                disabledBackgroundColor: Colors.white24,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _applying ? 'Applying…' : _applyLabel,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 8,
            left: 12,
            child: SafeArea(
              child: TextButton.icon(
                onPressed: _chooseTheme,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(HugeIconsStroke.paintBoard),
                label: const Text('Themes'),
              ),
            ),
          ),
          // Close affordance: a real, labelled button for anyone who does not
          // want to rely on the barrier or the Cancel text.
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: IconButton(
                key: const ValueKey('balance-card-selector-close'),
                onPressed: _cancel,
                tooltip: 'Close the card selector',
                icon: Icon(
                  HugeIconsStroke.cancel01,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One wallet on the selector's lower pager: the real pouch at full size, the
/// way the card above it is shown, with a quiet name tag on the leather and
/// an "Applied" tag on the one in use.
class _WalletPage extends StatelessWidget {
  const _WalletPage({
    super.key,
    required this.material,
    required this.dark,
    required this.isPreview,
    required this.isApplied,
  });

  final WalletMaterial material;
  final bool dark;
  final bool isPreview;
  final bool isApplied;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: isPreview ? 1 : 0.62,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: WalletPocketSurface(
              mouthY: 8,
              dark: dark,
              material: material,
            ),
          ),
          Positioned(
            left: 18,
            bottom: 16,
            child: _PouchTag(text: material.label),
          ),
          if (isApplied)
            const Positioned(
              right: 18,
              bottom: 16,
              child: _PouchTag(text: 'Applied'),
            ),
        ],
      ),
    );
  }
}

class _PouchTag extends StatelessWidget {
  const _PouchTag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          text,
          style: const TextStyle(
            color: Color(0xFFF5F6F8),
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }
}

/// One card in the selector: the real painted face, plus its state badge.
class _SelectorCard extends StatelessWidget {
  const _SelectorCard({
    super.key,
    required this.variant,
    required this.isPreview,
    required this.isApplied,
  });

  final BalanceCardVariant variant;
  final bool isPreview;
  final bool isApplied;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: isPreview ? 1.0 : 0.96,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: isPreview ? 1.0 : 0.72,
        duration: const Duration(milliseconds: 180),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    BalanceCardGeometry.radius,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.34),
                      blurRadius: 28,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: AzamanCardSurface(
                  variant: variant,
                  radius: BalanceCardGeometry.radius,
                  showChip: false,
                  // A preview shows the card DESIGN, never a second rendering
                  // of the user's balances.
                  child: const SizedBox.shrink(),
                ),
              ),
            ),
            if (isApplied)
              Positioned(
                right: 12,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.28),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        HugeIconsStroke.tick02,
                        size: 11,
                        color: kCardPalettes[variant]!.inkPrimary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'APPLIED',
                        style: TextStyle(
                          color: kCardPalettes[variant]!.inkPrimary,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
