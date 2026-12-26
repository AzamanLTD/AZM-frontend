// =============================================================================
// Post a product: choose from the shop's own shelf and it is ready. The story is
// the product's own picture, so nothing has to be photographed. The shop may choose
// which picture leads, add a few words, or lead with a photo of its own.
//
// With a product's own picture nothing is uploaded, and this screen waits for
// the server's answer. With a photo the outbox takes the story, as it does for
// any other, and the member's own ring says what became of it.
// =============================================================================

import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/models/story_shop.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/shared_bill_models.dart' show ghsOrDash;
import 'package:azaman/models/story_sale.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/store_shelf.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/stories/product/story_product_preview.dart';
import 'package:azaman/widgets/stories/store_sale_picker.dart';
import 'package:azaman/widgets/stories/story_selling_today.dart';
import 'package:azaman/widgets/stories/viewer/story_pending_note.dart';

/// Picks a photo from the phone (replaced in tests).
final storePhotoPickerProvider = Provider<Future<XFile?> Function()>(
  (ref) =>
      () => ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2160,
        imageQuality: 92,
      ),
);

class StoreStoryScreen extends ConsumerStatefulWidget {
  const StoreStoryScreen({
    super.key,
    required this.business,
    this.items = const [],
    this.pickFirst = false,
  });

  final BusinessProfile business;

  /// Opens the shelf at once, for somebody who came here to choose.
  final bool pickFirst;

  /// Chosen before the screen opened, such as the product it was opened from.
  final List<StorySaleItem> items;

  @override
  ConsumerState<StoreStoryScreen> createState() => _StoreStoryScreenState();
}

class _StoreStoryScreenState extends ConsumerState<StoreStoryScreen> {
  late List<StorySaleItem> _items = [...widget.items];
  final _words = TextEditingController();

  /// One of the items' own pictures; the first of them until one is chosen.
  String? _picture;
  XFile? _photo;
  bool _posting = false;
  bool _mayBePosted = false;
  String? _notice;

  List<String> get _pictures => [for (final item in _items) ...item.pictures];
  String? get _shown =>
      _pictures.contains(_picture) ? _picture : _pictures.firstOrNull;

  @override
  void initState() {
    super.initState();
    if (widget.pickFirst && _items.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _chooseFirst();
      });
    }
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  /// Opens the shelf, unless nothing from it can be posted today. That is not
  /// waited for long: the shelf says it too.
  Future<void> _chooseFirst() async {
    final today = await ref
        .read(storySellingTodayProvider(widget.business.id).future)
        .timeout(const Duration(seconds: 2), onTimeout: () => null);
    if (!mounted) return;
    if (today?.usedUp(ref.read(storyDayClockProvider)()) ?? false) return;
    await _choose();
  }

  /// To the camera and the library, for a story without products.
  void _ordinary() {
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).pop();
    // Somebody who came to choose came from there.
    if (!widget.pickFirst) router?.pushNamed(AzRouteNames.storyCamera);
  }

  Future<void> _choose() async {
    final chosen = await pickStorySale(
      context,
      business: widget.business,
      chosen: _items,
    );
    if (chosen != null && mounted) setState(() => _items = chosen);
  }

  Future<void> _takePhoto() async {
    try {
      final photo = await ref.read(storePhotoPickerProvider)();
      if (photo != null && mounted) setState(() => _photo = photo);
    } catch (_) {
      if (mounted) setState(() => _notice = 'We could not open your photos.');
    }
  }

  Future<void> _post() async {
    if (_posting || _items.isEmpty) return;
    if (_mayBePosted && !await confirmPostStoryAgain(context)) return;
    if (!mounted) return;
    setState(() {
      _posting = true;
      _notice = null;
    });
    final sale = StorySale.of(widget.business.id, _items);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final container = ProviderScope.containerOf(context, listen: false);
    void say(String text) => messenger?.showSnackBar(azMessage(text));
    final photo = _photo;
    try {
      if (photo != null) {
        final upload = await readStoryMedia(photo, video: false);
        if (!mounted) return;
        container
            .read(storyOutboxProvider)
            .post(upload.meant(sale: sale), video: false, caption: _words.text);
        say('Sending. Your own story ring says when it is up.');
      } else {
        await publishSaleStory(
          container.read(apiClientProvider),
          sale,
          caption: _words.text,
          picture: _shown,
        );
        if (container.exists(storyFeedProvider)) {
          unawaited(container.read(storyFeedProvider.notifier).load());
        }
        AzamanHaptics.confirm();
        say('Story posted');
      }
      if (mounted) Navigator.of(context).pop(true);
    } on StoryPublishFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _posting = false;
        _mayBePosted = _mayBePosted || failure.mayBePosted;
        _notice = '${failure.message} Your work is still here.';
      });
      // Another phone may have taken the last place.
      ref.invalidate(storySellingTodayProvider(widget.business.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final quiet = AzText.body.copyWith(color: colors.textSecondary);
    final today = ref
        .watch(storySellingTodayProvider(widget.business.id))
        .valueOrNull;
    final usedUp = today?.usedUp(ref.watch(storyDayClockProvider)()) ?? false;
    final ready =
        !usedUp && _items.isNotEmpty && (_photo != null || _shown != null);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: const Text('Post a product'),
      ),
      body: AbsorbPointer(
        absorbing: _posting,
        child: ListView(
          padding: const EdgeInsets.all(AzSpace.xl),
          children: [
            Center(
              child: StorySellingTodayNote(
                businessId: widget.business.id,
                onOrdinary: _ordinary,
              ),
            ),
            const SizedBox(height: AzSpace.md),
            // With nothing left today and nothing begun, there is only the reason.
            if (_items.isNotEmpty || _photo != null || !usedUp) ...[
              Center(child: _preview(colors)),
              const SizedBox(height: AzSpace.md),
              _wordsField(colors),
              if (_photo == null && _pictures.length > 1) _pictureRow(colors),
              Align(
                child: TextButton.icon(
                  key: const ValueKey('store-story-photo'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: _photo == null
                      ? _takePhoto
                      : () => setState(() => _photo = null),
                  icon: const Icon(HugeIconsStroke.image01, size: 20),
                  label: Text(
                    _photo == null
                        ? 'Use a photo from my phone'
                        : 'Use the product\'s picture',
                  ),
                ),
              ),
              const SizedBox(height: AzSpace.md),
              for (final item in _items) _itemRow(item, colors),
              OutlinedButton.icon(
                key: const ValueKey('store-story-choose'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _choose,
                icon: const Icon(HugeIconsStroke.add01, size: 20),
                label: Text(
                  _items.isEmpty
                      ? 'Choose what to sell'
                      : 'Change what it sells',
                ),
              ),
              const SizedBox(height: AzSpace.lg),
              if (_notice != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AzSpace.md),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _notice!,
                      key: const ValueKey('store-story-notice'),
                      style: AzText.body.copyWith(color: colors.danger),
                    ),
                  ),
                ),
              FilledButton(
                key: const ValueKey('store-story-post'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: ready && !_posting ? _post : null,
                child: Text(_posting ? 'Posting…' : 'Post story'),
              ),
              const SizedBox(height: AzSpace.sm),
              Text(
                'Posted as ${widget.business.businessName}. It stays up for 24 '
                'hours. If something sells out or its price changes, the story '
                'shows that.',
                textAlign: TextAlign.center,
                style: quiet,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The story as it would be read back, so that the preview is made from the
  /// same things in the same order.
  StoryItem get _story {
    final shop = widget.business;
    return StoryItem(
      id: 'preview',
      // A photo of the shop's own leads with the first product.
      mediaUrl: _photo == null ? _shown ?? '' : '',
      mediaType: 'IMAGE',
      linkedBizId: shop.id,
      durationSeconds: 5,
      boosted: false,
      seen: true,
      createdAt: DateTime.now(),
      offers: [for (final item in _items) item.preview],
      shop: StoryShopBrand(
        id: shop.id,
        bizId: shop.bizId,
        name: shop.businessName,
        logoUrl: shop.logoUrl,
        vertical: shop.category,
        accent: storyShopColor(shop.brandAccentColor),
      ),
    );
  }

  ImageProvider? get _photoShown {
    final photo = _photo;
    if (photo == null) return null;
    return kIsWeb ? NetworkImage(photo.path) : FileImage(File(photo.path));
  }

  Widget _wordsField(AzamanColors colors) => TextField(
    key: const ValueKey('store-story-words'),
    controller: _words,
    maxLength: 500,
    minLines: 1,
    maxLines: 4,
    style: AzText.bodyL.copyWith(color: colors.textPrimary),
    decoration: InputDecoration(
      hintText: 'Add a few words (optional)',
      filled: true,
      fillColor: colors.softSurface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
    ),
  );

  Widget _preview(AzamanColors colors) {
    if (_items.isNotEmpty && (_photo != null || _shown != null)) {
      return StoryProductPreview(
        key: const ValueKey('store-story-preview'),
        story: _story,
        photo: _photoShown,
        words: _words,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        key: const ValueKey('store-story-preview'),
        width: 200,
        height: 320,
        child: ColoredBox(
          color: Colors.black,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AzSpace.lg),
              child: Text(
                _items.isEmpty
                    ? _photo == null
                          ? 'Choose a product'
                          : 'Your photo is ready. Choose a product'
                    : 'Add a photo to post this',
                textAlign: TextAlign.center,
                style: AzText.body.copyWith(color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pictureRow(AzamanColors colors) {
    final shown = _shown;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, url) in _pictures.indexed)
            Semantics(
              button: true,
              selected: url == shown,
              label: 'Use picture ${i + 1}',
              excludeSemantics: true,
              child: GestureDetector(
                key: ValueKey('store-story-picture-$i'),
                onTap: () => setState(() => _picture = url),
                child: Container(
                  margin: const EdgeInsets.only(right: AzSpace.sm),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      width: 2,
                      color: url == shown ? colors.accent : Colors.transparent,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AzamanNetworkImage(
                      imageUrl: url,
                      width: 52,
                      height: 52,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _itemRow(StorySaleItem item, AzamanColors colors) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: ChatAvatar(
      imageUrl: item.pictures.firstOrNull,
      name: item.name,
      size: 44,
    ),
    title: Text(
      item.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AzText.bodyL.copyWith(color: colors.textPrimary),
    ),
    subtitle: Text(
      [ghsOrDash(item.priceGhs), ?item.detail].join(' · '),
      style: AzText.bodyS.copyWith(color: colors.textSecondary),
    ),
    trailing: IconButton(
      tooltip: 'Take ${item.name} off the story',
      icon: const Icon(HugeIconsStroke.cancel01, size: 20),
      onPressed: () => setState(
        () => _items = [
          for (final other in _items)
            if (other != item) other,
        ],
      ),
    ),
  );
}
