// =============================================================================
// AZAMAN — Loyalty Cards Screen (Customer)
//
// View all loyalty/stamp cards across businesses. See stamp progress,
// redeem rewards, and track points.
//
// Reference: Starbucks Rewards, Punchh loyalty cards, Stamp Me
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/screens/wallet/wallet_pass_screen.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/rive/az_rive_loaders.dart';
import 'package:azaman/widgets/rive/az_rive_result.dart';
import 'package:azaman/widgets/az_message.dart';

// ── State ─────────────────────────────────────────────────────────────────────

final loyaltyCardsProvider =
    StateNotifierProvider.autoDispose<
      LoyaltyCardsNotifier,
      AsyncValue<List<Map<String, dynamic>>>
    >((ref) {
      return LoyaltyCardsNotifier()..load();
    });

class LoyaltyCardsNotifier
    extends StateNotifier<AsyncValue<List<Map<String, dynamic>>>> {
  LoyaltyCardsNotifier() : super(const AsyncValue.loading());

  Future<void> load() async {
    state = const AsyncValue.loading();
    try {
      final res = await apiClient.get('/loyalty/me/cards');
      if (res.statusCode != 200) throw Exception('Failed');
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final list = (body['data'] as List? ?? [])
          .map((c) => c as Map<String, dynamic>)
          .toList();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<bool> redeem(String programId) async {
    try {
      await apiClient.post('/loyalty/me/programs/$programId/redeem', {});
      await load();
      return true;
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> _parseBody(dynamic res) {
    if (res is Map<String, dynamic>) return res;
    return <String, dynamic>{};
  }
}

// ── Screen ────────────────────────────────────────────────────────────────────

class LoyaltyCardsScreen extends ConsumerStatefulWidget {
  const LoyaltyCardsScreen({super.key});

  @override
  ConsumerState<LoyaltyCardsScreen> createState() => _LoyaltyCardsScreenState();
}

/// The stamp progress line on a card: "7 / 10 stamps", or "— / 10 stamps" when
/// the server sent no count. An unknown count is never shown as 0.
String loyaltyStampsLabel(int? collected, int required) =>
    '${collected ?? '—'} / $required stamps';

class _LoyaltyCardsScreenState extends ConsumerState<LoyaltyCardsScreen> {
  Future<void> _redeem(
    BuildContext context,
    AzamanColors colors,
    String programId,
  ) async {
    AzamanHaptics.confirm();
    final success = await ref
        .read(loyaltyCardsProvider.notifier)
        .redeem(programId);
    if (!context.mounted) return;
    // Only now, with the server's answer in hand.
    showAzRiveResult(context, success: success);
    ScaffoldMessenger.of(context).showSnackBar(
      azMessage(
        success
            ? 'Reward redeemed! Show this to the business.'
            : 'Could not redeem. Try again.',
        kind: success ? AzMessageKind.done : AzMessageKind.problem,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final cards = ref.watch(loyaltyCardsProvider);
    final count = cards.valueOrNull?.length;

    return Scaffold(
      backgroundColor: colors.background,
      body: AzTwoToneFrame(
        title: 'Loyalty Cards',
        doodles: DoodlePage.marketplace,
        scrollKey: const ValueKey('loyalty-scroll'),
        onRefresh: () => ref.read(loyaltyCardsProvider.notifier).load(),
        upper: (context, tone) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Text(
            // Unknown while loading or failed: a dash, never "0 cards".
            count == null
                ? 'Your cards: —'
                : count == 1
                ? '1 card'
                : '$count cards',
            key: const ValueKey('loyalty-count'),
            style: TextStyle(
              color: tone.upper.textSecondary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        lower: (context, tone) => cards.when(
          // The Rive loader; the original spinner stays as its fallback.
          loading: () => Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: AzRiveLoader(
                fallback: CircularProgressIndicator(color: colors.accent),
              ),
            ),
          ),
          error: (_, __) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: AzFrameCard(
              key: const ValueKey('loyalty-load-failed'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Couldn't load your loyalty cards.",
                    style: TextStyle(
                      color: tone.lowerInk,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Your stamps and points are safe.',
                    style: TextStyle(color: tone.lowerSecondaryInk),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    key: const ValueKey('loyalty-retry'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: tone.lowerInk,
                    ),
                    onPressed: () =>
                        ref.read(loyaltyCardsProvider.notifier).load(),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
          data: (list) {
            if (list.isEmpty) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(32, 40, 32, 0),
                child: Column(
                  key: const ValueKey('loyalty-empty'),
                  children: [
                    Icon(
                      HugeIconsStroke.giftCard,
                      size: 48,
                      color: tone.lowerSecondaryInk,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No loyalty cards yet',
                      style: TextStyle(
                        color: tone.lowerInk,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Order from businesses with loyalty programs to start '
                      'earning rewards.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: tone.lowerSecondaryInk),
                    ),
                  ],
                ),
              );
            }
            final travel = AzMotion.of(context).travel;
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Column(
                children: [
                  for (var i = 0; i < list.length; i++)
                    _entrance(
                      travel,
                      i,
                      _LoyaltyCard(
                        card: list[i],
                        onRedeem: (programId) =>
                            _redeem(context, colors, programId),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Cards ease in one after another; with reduced motion they are simply
  /// there.
  Widget _entrance(bool travel, int i, Widget card) => travel
      ? card
            .animate()
            .fadeIn(delay: (60 * (i < 6 ? i : 6)).ms)
            .slideY(begin: 0.04)
      : card;
}

// ── Loyalty Card Widget ──────────────────────────────────────────────────────

const _cardShape = ContinuousRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(40)),
);

class _LoyaltyCard extends StatelessWidget {
  final Map<String, dynamic> card;
  final Future<void> Function(String programId) onRedeem;

  const _LoyaltyCard({required this.card, required this.onRedeem});

  @override
  Widget build(BuildContext context) {
    final program = (card['loyaltyProgram'] as Map<String, dynamic>?) ?? {};
    final biz = (program['businessProfile'] as Map<String, dynamic>?) ?? {};
    final type = program['type']?.toString() ?? 'STAMP';
    final stampsCollected = (card['stampsCollected'] as num?)?.toInt();
    final stampsRequired = (program['stampsRequired'] as num?)?.toInt() ?? 10;
    final pointsBalance = (card['pointsBalance'] as num?)?.toDouble();
    final cardColor = _parseColor(
      program['cardColor']?.toString() ?? '#FFD700',
    );
    final bizName = biz['businessName']?.toString() ?? 'Business';
    final bizLogo = biz['logoUrl']?.toString();
    final rewardDesc = program['rewardDescription']?.toString() ?? 'Reward';
    final totalRedeemed = (card['totalRewardsRedeemed'] as num?)?.toInt() ?? 0;

    final isRedeemable =
        type == 'STAMP' &&
        stampsCollected != null &&
        stampsCollected >= stampsRequired;

    // A flat colour field with no tinted shadow: the card colour is the
    // identity, a coloured glow behind it is not.
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: ShapeDecoration(
        shape: _cardShape,
        gradient: LinearGradient(
          colors: [cardColor, cardColor.withValues(alpha: 0.7)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: _cardShape),
        child: Stack(
          children: [
            // Decorative circles
            Positioned(
              right: -30,
              top: -30,
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.1),
                ),
              ),
            ),
            // Content
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(
                    children: [
                      _BizAvatar(name: bizName, logoUrl: bizLogo),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bizName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              program['name']?.toString() ?? 'Loyalty Program',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.8),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (totalRedeemed > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: ShapeDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            '$totalRedeemed redeemed',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Type-specific content
                  if (type == 'STAMP') ...[
                    _StampGrid(
                      collected: stampsCollected ?? 0,
                      required: stampsRequired,
                      cardColor: cardColor,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Reward: $rewardDesc',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: isRedeemable
                            ? () => onRedeem(program['id'] as String)
                            : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: cardColor,
                          disabledBackgroundColor: Colors.white24,
                          minimumSize: const Size(48, 48),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          isRedeemable
                              ? 'Redeem Reward'
                              : loyaltyStampsLabel(
                                  stampsCollected,
                                  stampsRequired,
                                ),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isRedeemable ? cardColor : Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // ── Phase 3: Apple/Google Wallet Pass ──
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => pushWithVerticalTransition(
                          context,
                          WalletPassScreen(
                            passType: 'loyalty',
                            itemId: card['id'] as String,
                            title: program['name'] as String? ?? 'Loyalty Card',
                          ),
                        ),
                        icon: const Icon(HugeIconsStroke.wallet01, size: 18),
                        label: const Text(
                          'Add to Wallet',
                          style: TextStyle(fontSize: 13),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                          minimumSize: const Size(48, 48),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                  ] else if (type == 'POINTS') ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          // Unknown is a dash, never 0 points.
                          pointsBalance == null
                              ? '—'
                              : pointsBalance.toStringAsFixed(0),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 36,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'points',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Reward: $rewardDesc',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 13,
                      ),
                    ),
                  ] else ...[
                    // TIER
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: ShapeDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        card['currentTier']?.toString() ?? '—',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Reward: $rewardDesc',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _parseColor(String hex) {
    try {
      return Color(int.parse(hex.replaceFirst('#', '0xFF')));
    } catch (_) {
      return const Color(0xFFFFD700);
    }
  }
}

/// The business mark: a squircle, the logo when there is one, the initial
/// otherwise.
class _BizAvatar extends StatelessWidget {
  const _BizAvatar({required this.name, required this.logoUrl});

  final String name;
  final String? logoUrl;

  @override
  Widget build(BuildContext context) {
    const shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(26)),
    );
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final fallback = Center(
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
    );
    return Semantics(
      label: name,
      child: ExcludeSemantics(
        child: Container(
          width: 40,
          height: 40,
          decoration: const ShapeDecoration(
            color: Colors.white24,
            shape: shape,
          ),
          child: ClipPath(
            clipper: const ShapeBorderClipper(shape: shape),
            child: logoUrl == null
                ? fallback
                : AzamanNetworkImage(
                    imageUrl: logoUrl,
                    width: 40,
                    height: 40,
                    placeholder: (_, __) => fallback,
                    errorWidget: (_, __, ___) => fallback,
                  ),
          ),
        ),
      ),
    );
  }
}

// ── Stamp Grid ──────────────────────────────────────────────────────────────────

class _StampGrid extends StatelessWidget {
  final int collected;
  final int required;
  final Color cardColor;

  const _StampGrid({
    required this.collected,
    required this.required,
    required this.cardColor,
  });

  @override
  Widget build(BuildContext context) {
    // Determine grid columns based on required stamps
    final cols = required <= 6 ? 6 : (required <= 10 ? 5 : 6);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: List.generate(required, (i) {
        final isStamped = i < collected;
        return Container(
          width: cols == 6 ? 38 : 42,
          height: cols == 6 ? 38 : 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isStamped
                ? Colors.white
                : Colors.white.withValues(alpha: 0.15),
            border: Border.all(
              color: isStamped
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.3),
              width: isStamped ? 0 : 1.5,
            ),
          ),
          child: isStamped
              ? Icon(
                  HugeIconsSolid.checkmarkBadge02,
                  color: cardColor,
                  size: 20,
                )
              : null,
        );
      }),
    );
  }
}
