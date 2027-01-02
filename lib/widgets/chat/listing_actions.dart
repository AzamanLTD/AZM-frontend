import 'package:azaman/services/story_actions.dart';
import 'package:azaman/services/chat_media_service.dart' show LinkPreview;
import 'package:azaman/widgets/chat_product_preview.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'dart:convert';
import 'package:go_router/go_router.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/config.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/utils/chat_links.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/chat/chat_link_text.dart';

class ListingActions extends ConsumerStatefulWidget {
  ListingActions(
    this.card, {
    this.preview,
    this.photo,
    this.footer,
    this.isMe = false,
  }) : super(key: ValueKey(card.withShortcut(card.shortcut)));
  final LinkPreview? preview;
  final Widget? photo;
  final Widget? footer;
  final bool isMe;
  final ListingCard card;
  String get store => card.bizId;

  @override
  ConsumerState<ListingActions> createState() => _ListingActionsState();
}

class _ListingActionsState extends ConsumerState<ListingActions> {
  bool busy = false;

  Future<void> chat() async {
    if (busy) return;
    final auth = ref.read(authProvider);
    final owner = auth.user?.id;
    final route = ModalRoute.of(context);
    bool current() =>
        mounted &&
        route?.isCurrent != false &&
        ref.read(authProvider).user?.id == owner &&
        !ref.read(authProvider).sessionUnconfirmed;
    void notice(String text) =>
        ScaffoldMessenger.of(context).showSnackBar(azMessage(text));
    if (owner == null || auth.sessionUnconfirmed || AppConfig.demoMode) {
      notice('Sign in to chat with this store.');
      return;
    }
    setState(() => busy = true);
    try {
      final store = await ref
          .read(businessServiceProvider)
          .getBusinessByBizId(widget.store);
      if (!current()) return;
      if (store == null ||
          store.isSuspended ||
          store.bizId != widget.store ||
          store.id.trim().isEmpty ||
          store.businessName.trim().isEmpty) {
        notice('This store is unavailable.');
        return;
      }
      // The customer reply endpoint only permits established conversations.
      // Look up this one thread on demand, without sending a first message.
      final res = await ref
          .read(apiClientProvider)
          .get(
            '/direct-messages/my-thread?businessId=${Uri.encodeQueryComponent(store.id)}',
          );
      if (!current()) return;
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (res.statusCode != 200 ||
          body is! Map ||
          body['success'] != true ||
          body['messages'] is! List) {
        throw const FormatException();
      }
      if ((body['messages'] as List).isEmpty) {
        if (!mounted) return;
        final code = store.bizId;
        ScaffoldMessenger.of(context).showSnackBar(
          azMessage(
            store.category == 'RETAIL'
                ? 'To start a chat, ask about an item in this store.'
                : 'No conversation yet. Browse this business to see its options.',
            action: SnackBarAction(
              label: 'Browse',
              onPressed: () {
                if (current() && widget.store == code) {
                  context.push('/business/$code');
                }
              },
            ),
          ),
        );
        return;
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProductQuestionScreen.support(
            businessId: store.id,
            name: store.businessName,
            canReply: true,
          ),
        ),
      );
    } catch (_) {
      if (current()) notice('Could not open this store chat. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void openListing() {
    final link = firstWebLink(widget.card.url);
    if (link != null) openChatLink(context, link);
  }

  String? savedFor;

  Future<void> toggleSaved() async {
    if (busy) return;
    final auth = ref.read(authProvider);
    final owner = auth.user?.id.toString();
    final product = chatProductRef(
      widget.card.url.substring(Uri.parse(widget.card.url).origin.length),
    );
    final route = ModalRoute.of(context);
    void notice(String message) =>
        ScaffoldMessenger.of(context).showSnackBar(azMessage(message));
    if (owner == null ||
        !auth.isAuthenticated ||
        auth.sessionUnconfirmed ||
        AppConfig.demoMode) {
      notice('Sign in to save this item.');
      return;
    }
    if (product == null) return;
    bool current() =>
        mounted &&
        route?.isCurrent != false &&
        ref.read(authProvider).user?.id.toString() == owner &&
        !ref.read(authProvider).sessionUnconfirmed;
    final save = savedFor != owner;
    setState(() => busy = true);
    try {
      final confirmed = await product.setSaved(
        business: ref.read(businessServiceProvider),
        actions: ref.read(storyActionsProvider),
        save: save,
        current: current,
      );
      if (!current()) return;
      if (!confirmed) {
        notice('This item is no longer available from this store.');
        return;
      }
      ref.invalidate(savedProductsProvider);
      setState(() => savedFor = save ? owner : null);
    } catch (_) {
      if (current()) notice('Could not confirm that change. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final tone =
        ChatToneScope.maybeOf(context) ?? ChatTone.of(ref.watch(themeProvider));
    final ink = widget.isMe ? tone.outgoingInk : tone.incomingInk;
    final fill = widget.isMe ? tone.outgoingFill : tone.incomingFill;
    final muted = ink.withValues(alpha: .75);
    final saved =
        savedFor != null &&
        ref.watch(authProvider.select((auth) => auth.user?.id.toString())) ==
            savedFor;
    void store() => context.push('/business/${widget.store}');
    final title = widget.preview?.title?.trim() ?? '';
    final info = widget.preview?.description?.trim() ?? '';
    final seller = info.lastIndexOf('Sold by ');
    final merchant = card.product && seller >= 0
        ? info.substring(seller + 8).trim()
        : '';
    final details = seller >= 0
        ? info.substring(0, seller).replaceFirst(RegExp(r'\s*·\s*$'), '').trim()
        : info;
    final price = RegExp(
      r'^GH₵ [0-9,]+(?:\.[0-9]{1,2})?(?= |$)',
    ).firstMatch(details)?.group(0);
    final note = price == null
        ? details
        : details.substring(price.length).trim();
    final primary = FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: fill,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 9),
      ),
      onPressed: card.product ? openListing : store,
      child: Text(
        card.product ? 'View item' : 'Open store',
        textAlign: TextAlign.center,
      ),
    );
    final extra = TextButton(
      style: TextButton.styleFrom(
        backgroundColor: ink.withValues(alpha: .10),
        foregroundColor: ink,
        disabledForegroundColor: muted,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 9),
      ),
      onPressed: busy
          ? null
          : switch (card.shortcut) {
              ListingShortcut.none => null,
              ListingShortcut.save => toggleSaved,
              ListingShortcut.store => store,
              ListingShortcut.chat => chat,
            },
      child: Text(switch (card.shortcut) {
        ListingShortcut.none => '',
        ListingShortcut.save =>
          busy
              ? (saved ? 'Removing…' : 'Saving…')
              : saved
              ? 'Remove'
              : 'Save',
        ListingShortcut.store => 'Open store',
        ListingShortcut.chat => busy ? 'Opening…' : 'Chat',
      }, textAlign: TextAlign.center),
    );
    return SizedBox(
      width: 300,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: const ValueKey('listing_summary'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
                bottom: Radius.circular(7),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (saved)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Icon(HugeIconsStroke.tick02, color: ink, size: 18),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Saved to your products',
                              style: TextStyle(
                                color: ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: 70,
                        height: 70,
                        color: ink.withValues(alpha: .08),
                        child:
                            widget.photo ??
                            Icon(
                              card.product
                                  ? HugeIconsStroke.shoppingBag01
                                  : HugeIconsStroke.store01,
                              color: muted,
                              size: 30,
                            ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title.isNotEmpty
                                ? title
                                : card.product
                                ? 'Shared item'
                                : 'Shared store',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: 16,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 5),
                          if (merchant.isNotEmpty)
                            Text(
                              merchant,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: muted, fontSize: 13),
                            ),
                          Text(
                            card.bizId,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(color: muted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (card.product && details.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  if (price != null)
                    Text(
                      price,
                      style: TextStyle(
                        color: ink,
                        fontSize: 22,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  Text(
                    price == null
                        ? note
                        : note.startsWith('before options')
                        ? 'Price before options when shared'
                        : 'Price when shared',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 2),
          Container(
            key: const ValueKey('listing_controls'),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(7),
                bottom: Radius.circular(20),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (card.shortcut == ListingShortcut.none)
                  primary
                else
                  LayoutBuilder(
                    builder: (context, box) =>
                        box.maxWidth < 205 ||
                            MediaQuery.textScalerOf(context).scale(14) > 18
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              primary,
                              const SizedBox(height: 6),
                              extra,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: extra),
                              const SizedBox(width: 7),
                              Expanded(child: primary),
                            ],
                          ),
                  ),
                if (widget.footer != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, right: 4),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: widget.footer,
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
