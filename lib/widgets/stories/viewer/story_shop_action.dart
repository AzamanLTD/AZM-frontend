// =============================================================================
// AZAMAN — STORY VIEWER: WHAT A SHOP'S STORY LEADS TO
//
// One main button by vertical (Order, Buy, Book a room, Find a seat, Get fuel)
// that opens the exact product, room or trip the story shows, or the business
// when it shows none. Follow and Message are the second line, offered only
// where the server takes them.
//
// The server decides what can be finished now (services/story_actions.dart).
// When it cannot, the reason stands where the price would be, and the button
// only offers the page. No money moves from a story.
//
// A server without the route shows the earlier business tray instead.
//
// Pages open imperatively, above the viewer, which is itself an imperative
// route: go_router's push would land them below it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/share/shared_departure.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/shared_bill_models.dart' show ghsOrDash;
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/stories/viewer/story_business_tray.dart';

/// The page the main button opens.
@visibleForTesting
Widget storyShopPage(StoryShop shop) {
  final item = shop.isReady ? shop.item : null;
  return switch (item?.kind) {
    StoryShopItemKind.trip => SharedDeparture(tripId: item!.id),
    StoryShopItemKind.room => BusinessProfileScreen(
      bizId: shop.bizId,
      initialRoomId: item!.id,
    ),
    StoryShopItemKind.product => BusinessProfileScreen(
      bizId: shop.bizId,
      initialProductId: item!.id,
    ),
    null => BusinessProfileScreen(bizId: shop.bizId),
  };
}

/// The conversation Message opens, or null when there is none to open.
@visibleForTesting
Widget? storyShopConversation(StoryShop shop) {
  final item = shop.item;
  return switch (shop.message) {
    StoryShopMessage.product when item != null => ProductQuestionScreen(
      business: BusinessProfile.fromJson({
        'id': shop.id,
        'bizId': shop.bizId,
        'businessName': shop.name,
        'logoUrl': shop.logoUrl,
        'category': shop.vertical,
      }),
      product: BusinessProduct.fromJson({
        'id': item.id,
        'businessProfileId': shop.id,
        'name': item.name,
        'imageUrls': [?item.imageUrl],
        'priceGhs': item.priceGhs,
      }),
    ),
    StoryShopMessage.trip when item != null => ProductQuestionScreen.trip(
      businessId: shop.id,
      name: shop.name,
      tripId: item.id,
      tripLabel: item.name,
    ),
    StoryShopMessage.thread => ProductQuestionScreen.support(
      businessId: shop.id,
      name: shop.name,
      canReply: true,
    ),
    _ => null,
  };
}

class StoryShopAction extends ConsumerWidget {
  const StoryShopAction({
    super.key,
    required this.storyId,
    required this.bizId,
    required this.onPause,
    required this.onResume,
  });

  final String storyId;

  /// The business the story names, for a server without the route.
  final String bizId;

  /// The story waits while a page is above it.
  final VoidCallback onPause;
  final VoidCallback onResume;

  Future<void> _open(BuildContext context, WidgetRef ref, Widget page) async {
    AzamanHaptics.selection();
    onPause();
    final container = ProviderScope.containerOf(context, listen: false);
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
    // Something may have been bought, or sold out, meanwhile.
    container.invalidate(storyShopProvider(storyId));
    onResume();
  }

  bool _known(WidgetRef ref) => ref
      .read(businessSearchProvider)
      .results
      .any((b) => b.id == bizId || b.bizId == bizId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(storyShopProvider(storyId));
    final settled = answer.hasValue && !answer.hasError;
    final shop = settled ? answer.requireValue : null;
    // The tray also stands in while the answer is on its way, or did not come,
    // for a business the phone already knows.
    if (shop == null && (settled || _known(ref))) {
      return StoryBusinessTray(
        bizId: bizId,
        onPause: onPause,
        onResume: onResume,
      );
    }
    if (answer.hasError && !answer.isLoading) {
      return _Card(
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AzSpace.md,
          children: [
            Text(
              'We could not load this shop.',
              style: AzText.body.copyWith(color: Colors.white),
            ),
            TextButton(
              style: _quiet,
              onPressed: () => ref.invalidate(storyShopProvider(storyId)),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    if (shop == null) return const SizedBox.shrink();
    final item = shop.item;
    final detail = shop.notice ?? (item == null ? null : _priceLine(item));
    final conversation = storyShopConversation(shop);
    return _Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ChatAvatar(
                imageUrl: item?.imageUrl ?? shop.logoUrl,
                name: shop.name,
                size: 40,
              ),
              const SizedBox(width: AzSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item == null ? shop.name : item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.label.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (detail != null)
                      Text(
                        detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.bodyS.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    if (item != null)
                      Text(
                        shop.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.bodyS.copyWith(
                          color: Colors.white.withValues(alpha: 0.7),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AzSpace.sm),
          FilledButton(
            key: const ValueKey('story-shop-main'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              // White is the promise that it can be finished now.
              backgroundColor: shop.isReady
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.16),
              foregroundColor: shop.isReady ? Colors.black : Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AzRadius.lg),
              ),
              textStyle: AzText.button,
            ),
            onPressed: () => _open(context, ref, storyShopPage(shop)),
            child: Text(shop.actionLabel, textAlign: TextAlign.center),
          ),
          if (!shop.isOwner)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AzSpace.lg,
              children: [
                _FollowButton(
                  key: ValueKey('story-follow-${shop.id}'),
                  businessId: shop.id,
                  following: shop.following,
                ),
                if (conversation != null)
                  TextButton(
                    key: const ValueKey('story-shop-message'),
                    style: _quiet,
                    onPressed: () => _open(context, ref, conversation),
                    child: const Text('Message'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  static String _priceLine(StoryShopItem item) {
    final price = ghsOrDash(item.priceGhs);
    return switch (item.kind) {
      StoryShopItemKind.room => '$price a night',
      StoryShopItemKind.trip when item.priceGhs != null => 'from $price',
      _ => price,
    };
  }
}

final ButtonStyle _quiet = TextButton.styleFrom(
  foregroundColor: Colors.white,
  disabledForegroundColor: Colors.white.withValues(alpha: 0.6),
  minimumSize: const Size(48, 48),
  padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
  textStyle: AzText.button,
);

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('story-shop-action'),
    margin: const EdgeInsets.only(bottom: AzSpace.sm),
    padding: const EdgeInsets.fromLTRB(
      AzSpace.md,
      AzSpace.md,
      AzSpace.md,
      AzSpace.xs,
    ),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(AzRadius.xl),
    ),
    child: child,
  );
}

/// Follow, or stop following. It changes only once the server has.
class _FollowButton extends ConsumerStatefulWidget {
  const _FollowButton({
    super.key,
    required this.businessId,
    required this.following,
  });

  final String businessId;
  final bool following;

  @override
  ConsumerState<_FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<_FollowButton> {
  late bool _following = widget.following;
  bool _asking = false;

  @override
  void didUpdateWidget(_FollowButton old) {
    super.didUpdateWidget(old);
    if (old.following != widget.following) _following = widget.following;
  }

  Future<void> _toggle() async {
    final want = !_following;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _asking = true);
    try {
      await ref
          .read(storyActionsProvider)
          .follow(widget.businessId, follow: want);
      AzamanHaptics.confirm();
      if (mounted) setState(() => _following = want);
    } on StoryActionFailure catch (e) {
      if (messenger != null && messenger.mounted) {
        messenger.showSnackBar(azMessage(e.message));
      }
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(
    style: _quiet,
    onPressed: _asking ? null : _toggle,
    child: Text(
      _following ? 'Following' : 'Follow',
      semanticsLabel: _following ? 'Following. Tap to stop.' : 'Follow',
    ),
  );
}
