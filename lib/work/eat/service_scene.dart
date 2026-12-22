import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/work/eat/kitchen_data.dart';

// Match the portal's cash till gate. A menu viewer cannot record sales.
bool canTakeaway(StaffAccess a) =>
    a.canUseTill &&
    a.canAny(const [
      'restaurant.menu.view',
      'restaurant.menu.manage',
      'retail.view',
      'retail.manage',
    ]);
final takeawayChoice = StateProvider.autoDispose.family<bool, String>(
  (_, _) => false,
);
bool showingTakeaway(StaffAccess a, WidgetRef ref) =>
    canTakeaway(a) &&
    ((!a.canWaitTables && !a.canViewKitchen) ||
        ref.watch(takeawayChoice(a.business.id)));

final floorChoice = StateProvider.autoDispose.family<bool, String>(
  (_, _) => true,
);
bool showingFloor(StaffAccess access, WidgetRef ref) =>
    access.canWaitTables &&
    (!access.canViewKitchen || ref.watch(floorChoice(access.business.id)));

Duration serviceDuration(AzTier tier) => switch (tier) {
  AzTier.full => const Duration(milliseconds: 340),
  AzTier.lite => const Duration(milliseconds: 150),
  AzTier.still => Duration.zero,
};

class ServiceScene extends ConsumerWidget {
  const ServiceScene({super.key, required this.floor});
  final bool floor;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tables = floor
        ? ref.watch(
            floorControllerProvider.select((v) => v.asData?.value.mine.length),
          )
        : null;
    final tickets = floor
        ? null
        : ref.watch(
            kitchenBoardProvider.select((v) => v.tickets.asData?.value.length),
          );
    final caption = floor
        ? (tables == null
              ? '\u2014'
              : '$tables assigned table${tables == 1 ? '' : 's'}')
        : (tickets == null
              ? '\u2014'
              : '$tickets ticket${tickets == 1 ? '' : 's'}');
    return WorkHeaderArt(
      compact: true,
      steady: true,
      title: floor ? 'My tables' : 'Kitchen',
      caption: caption,
      asset: floor ? 'dining_room' : 'dish_grill',
    );
  }
}

class WorkHeaderArt extends ConsumerWidget {
  const WorkHeaderArt({
    super.key,
    required this.title,
    required this.caption,
    required this.asset,
    this.compact = false,
    this.steady = false,
    this.hotel = false,
    this.motifs,
  });
  final String title, caption, asset;
  final bool compact, hotel, steady;
  final List<IconData>? motifs;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = azTierOf(context, ref);
    final h = compact || MediaQuery.sizeOf(context).height < 690 ? 86.0 : 132.0;
    return SizedBox(
      height: h,
      child: Stack(
        children: [
          for (int i = 0; i < 9; i++)
            Positioned(
              left: i % 5 * 77.0,
              top: i ~/ 5 * 68.0 + i % 3 * 11,
              child: Transform.rotate(
                angle: i.isEven ? .28 : -.34,
                child: Icon(
                  motifs?.isNotEmpty == true
                      ? motifs![i % motifs!.length]
                      : hotel
                      ? const [
                          HugeIconsStroke.key01,
                          HugeIconsStroke.hotel01,
                          HugeIconsStroke.bedSingle01,
                        ][i % 3]
                      : const [
                          HugeIconsStroke.dish01,
                          HugeIconsStroke.restaurant01,
                          HugeIconsStroke.chefHat,
                          HugeIconsStroke.coffee01,
                        ][i % 4],
                  color: Colors.white.withValues(alpha: .06),
                ),
              ),
            ),
          Row(
            children: [
              const SizedBox(width: 14),
              Expanded(
                flex: 6,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSwitcher(
                      duration: serviceDuration(tier),
                      child: SizedBox(
                        key: ValueKey(title),
                        height: 40,
                        width: double.infinity,
                        child: FittedBox(
                          alignment: Alignment.topLeft,
                          fit: BoxFit.scaleDown,
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      caption,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 5,
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(asset),
                  tween: Tween(
                    begin: steady || tier == AzTier.still ? 1.0 : 0.0,
                    end: 1.0,
                  ),
                  curve: Curves.easeOutCubic,
                  duration: serviceDuration(tier),
                  builder: (_, v, child) => Opacity(
                    opacity: v,
                    child: Transform.translate(
                      offset: Offset(tier == AzTier.full ? 24 * (1 - v) : 0, 0),
                      child: child,
                    ),
                  ),
                  child: asset.isEmpty
                      ? const Icon(
                          HugeIconsStroke.user,
                          size: 52,
                          color: Colors.white70,
                        )
                      : Image.asset(
                          asset.startsWith('assets/')
                              ? asset
                              : hotel
                              ? 'assets/render/stay/$asset.webp'
                              : 'assets/render/eat/$asset.webp',
                          height: h,
                          fit: BoxFit.contain,
                          excludeFromSemantics: true,
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class DishMark extends StatelessWidget {
  const DishMark(this.name, {super.key, this.size = 42});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final n = name.toLowerCase();
    final kind = switch (n) {
      _ when n.contains('rice') || n.contains('jollof') => 'rice',
      _ when n.contains('pizza') => 'pizza',
      _ when n.contains('burger') => 'burger',
      _ when n.contains('soup') => 'soup',
      _ when n.contains('grill') => 'grill',
      _ when n.contains('juice') || n.contains('drink') => 'drink',
      _ => 'bowl',
    };
    return Image.asset(
      'assets/render/eat/dish_$kind.webp',
      width: size,
      height: size,
      excludeFromSemantics: true,
      fit: BoxFit.contain,
    );
  }
}
