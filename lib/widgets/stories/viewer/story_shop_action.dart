// =============================================================================
// AZAMAN — STORY VIEWER: WHAT A SHOP'S STORY LEADS TO
//
// What the shop sells sits on the story as a small card with its name and
// price; with more than one, small pictures choose between them. One main
// button by vertical (Order, Buy, Book a room, Find a seat, Get fuel): a product
// goes through a short sheet to the checkout (story_buy.dart), a room or a trip
// opens its booking page, and without an item it opens the business. Follow and
// Message are the second line, offered only where the server takes them.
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

import 'package:azaman/widgets/azaman_sheet.dart';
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
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/stories/viewer/story_business_tray.dart';
import 'package:azaman/widgets/stories/viewer/stay_event_rsvp.dart';
import 'package:azaman/widgets/stories/viewer/story_buy.dart';

/// The page the main button opens for [chosen], the first item when none is
/// named. An item that cannot be had now opens the business instead.
Widget storyShopPage(StoryShop shop, [StoryShopItem? chosen]) {
  final wanted = chosen ?? shop.item;
  final item = wanted?.state == StoryShopState.ready ? wanted : null;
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
Widget? storyShopConversation(StoryShop shop, [StoryShopItem? about]) {
  final item = about ?? shop.item;
  return switch (shop.message) {
    StoryShopMessage.product when item != null => ProductQuestionScreen(
      business: storyShopBusiness(shop),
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

class StoryShopAction extends ConsumerStatefulWidget {
  const StoryShopAction({
    super.key,
    required this.storyId,
    this.eventVenue,
    required this.bizId,
    required this.onPause,
    required this.onResume,
  });

  final String storyId;
  final StoryShopBrand? eventVenue;

  /// The business the story names, for a server without the route.
  final String bizId;

  /// The story waits while a page is above it.
  final VoidCallback onPause;
  final VoidCallback onResume;

  @override
  ConsumerState<StoryShopAction> createState() => _StoryShopActionState();
}

class _StoryShopActionState extends ConsumerState<StoryShopAction> {
  /// The item the member picked; the first one until they do.
  String? _chosen;
  bool _busy = false;

  String get storyId => widget.storyId;
  String get bizId => widget.bizId;
  VoidCallback get onPause => widget.onPause;
  VoidCallback get onResume => widget.onResume;

  /// The story waits while [step] runs.
  Future<void> _away(Future<void> Function() step) async {
    if (_busy) return;
    AzamanHaptics.selection();
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _busy = true);
    onPause();
    try {
      await step();
    } finally {
      // Something may have been bought, or sold out, meanwhile.
      container.invalidate(storyShopProvider(storyId));
      if (mounted) {
        setState(() => _busy = false);
        onResume();
      }
    }
  }

  Future<void> _open(Widget page) => _away(
    () => Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page)),
  );

  Future<void> _main(StoryShop shop, StoryShopItem? item) {
    final buys =
        !shop.isOwner &&
        item != null &&
        item.kind == StoryShopItemKind.product &&
        item.state == StoryShopState.ready;
    return buys
        ? _away(
            () => buyFromStory(
              context,
              ref,
              storyId: storyId,
              shop: shop,
              item: item,
            ),
          )
        : _open(storyShopPage(shop, item));
  }

  bool _known() => ref
      .read(businessSearchProvider)
      .results
      .any((b) => b.id == bizId || b.bizId == bizId);

  @override
  Widget build(BuildContext context) {
    final answer = ref.watch(storyShopProvider(storyId));
    // While it is asked again, what is on screen stays.
    final settled = answer.hasValue && !answer.hasError;
    final shop = settled ? answer.requireValue : null;
    // The poster already carries a public venue. The action lookup may
    // add Follow or Message, but it must never change the destination.
    final venue = widget.eventVenue;
    if (venue != null && venue.id == bizId && venue.bizId.trim().isNotEmpty) {
      final matches =
          shop != null &&
          shop.id == venue.id &&
          shop.bizId == venue.bizId &&
          shop.vertical == 'HOSPITALITY';
      return _eventActions(venue, matches ? shop : null);
    }
    // The tray also stands in while the answer is on its way, or did not come,
    // for a business the phone already knows.
    if (shop == null && (settled || _known())) {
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
    final item =
        shop.items.where((i) => i.id == _chosen).firstOrNull ?? shop.item;
    final ready = (item?.state ?? shop.state) == StoryShopState.ready;
    final detail =
        shop.noticeFor(item) ?? (item == null ? null : _priceLine(item));
    final conversation = storyShopConversation(shop);
    return _Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (shop.items.length > 1) _choices(shop, item),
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
              backgroundColor: ready
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.16),
              foregroundColor: ready ? Colors.black : Colors.white,
              disabledBackgroundColor: Colors.white.withValues(alpha: 0.16),
              disabledForegroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AzRadius.lg),
              ),
              textStyle: AzText.button,
            ),
            onPressed: _busy ? null : () => _main(shop, item),
            child: _busy
                ? const AzTurning(size: 18, color: Colors.white)
                : Text(shop.actionLabelFor(item), textAlign: TextAlign.center),
          ),
          if (!shop.isOwner) _secondary(shop, conversation),
        ],
      ),
    );
  }

  Widget _eventActions(StoryShopBrand venue, StoryShop? shop) {
    return _Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Keep the main target under the same finger as actions resolve.
          if (shop != null && !shop.isOwner)
            _secondary(
              shop,
              shop.message == StoryShopMessage.thread
                  ? storyShopConversation(shop)
                  : null,
              event: venue is ScheduledEventVenue && venue.storyId == storyId
                  ? venue
                  : null,
            ),
          FilledButton(
            key: const ValueKey('story-shop-main'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: Colors.black,
              backgroundColor: Colors.white,
              textStyle: AzText.button,
            ),
            onPressed: _busy
                ? null
                : () => _open(BusinessProfileScreen(bizId: venue.bizId)),
            child: Text(
              'View venue',
              semanticsLabel: 'View venue, ${venue.name}',
            ),
          ),
        ],
      ),
    );
  }

  Widget _secondary(
    StoryShop shop,
    Widget? conversation, {
    ScheduledEventVenue? event,
  }) => Wrap(
    alignment: WrapAlignment.center,
    spacing: AzSpace.lg,
    children: [
      _FollowButton(
        key: ValueKey('story-follow-${shop.id}'),
        businessId: shop.id,
        following: shop.following,
      ),
      if (event != null)
        TextButton(
          key: const ValueKey('story-event-rsvp'),
          style: _quiet,
          onPressed: _busy
              ? null
              : () => _away(() async {
                  await AzamanSheet.showWhisper<void>(
                    context,
                    builder: (_) => StayEventRsvp(event: event),
                  );
                }),
          child: const Text('RSVP'),
        ),
      if (conversation != null)
        TextButton(
          key: const ValueKey('story-shop-message'),
          style: _quiet,
          onPressed: () => _open(conversation),
          child: const Text('Message'),
        ),
    ],
  );

  /// Small pictures of everything the story sells; one is chosen.
  void _choose(StoryShopItem item) {
    AzamanHaptics.selection();
    setState(() => _chosen = item.id);
  }

  Widget _choices(StoryShop shop, StoryShopItem? chosen) => Padding(
    padding: const EdgeInsets.only(bottom: AzSpace.md),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final item in shop.items)
            Padding(
              padding: const EdgeInsets.only(right: AzSpace.sm),
              child: Semantics(
                button: true,
                selected: item.id == chosen?.id,
                label: [item.name, ?shop.noticeFor(item)].join(', '),
                onTap: _busy ? null : () => _choose(item),
                excludeSemantics: true,
                child: GestureDetector(
                  key: ValueKey('story-shop-item-${item.id}'),
                  onTap: _busy ? null : () => _choose(item),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        width: 2,
                        color: item.id == chosen?.id
                            ? Colors.white
                            : Colors.transparent,
                      ),
                    ),
                    child: Opacity(
                      opacity: item.state == StoryShopState.ready ? 1 : 0.5,
                      child: ChatAvatar(
                        imageUrl: item.imageUrl,
                        name: item.name,
                        size: 48,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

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
