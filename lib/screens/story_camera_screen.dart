// Native capture and library selection feed the same story editor.
import 'package:flutter/material.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/screens/store_story_screen.dart';
import 'package:azaman/services/store_shelf.dart';
import 'package:azaman/widgets/captured_media.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_message.dart';

// ColorFilter presets — applied in real-time via ColorFiltered widget
enum StoryFilter { none, vivid, warm, cool, mono, sepia, vintage, dramatic }

extension StoryFilterX on StoryFilter {
  String get label {
    switch (this) {
      case StoryFilter.none:
        return 'Original';
      case StoryFilter.vivid:
        return 'Vivid';
      case StoryFilter.warm:
        return 'Warm';
      case StoryFilter.cool:
        return 'Cool';
      case StoryFilter.mono:
        return 'B&W';
      case StoryFilter.sepia:
        return 'Sepia';
      case StoryFilter.vintage:
        return 'Vintage';
      case StoryFilter.dramatic:
        return 'Dramatic';
    }
  }

  ColorFilter get colorFilter {
    switch (this) {
      case StoryFilter.none:
        return const ColorFilter.mode(Color(0x00000000), BlendMode.dst);
      case StoryFilter.vivid:
        return const ColorFilter.matrix([
          1.4, 0, 0, 0, 0, // R
          0, 1.4, 0, 0, 0, // G
          0, 0, 1.4, 0, 0, // B
          0, 0, 0, 1, 0, // A
        ]);
      case StoryFilter.warm:
        return const ColorFilter.matrix([
          1.2,
          0.1,
          0,
          0,
          15,
          0,
          1.1,
          0,
          0,
          5,
          0,
          0,
          0.9,
          0,
          -10,
          0,
          0,
          0,
          1,
          0,
        ]);
      case StoryFilter.cool:
        return const ColorFilter.matrix([
          0.9,
          0,
          0,
          0,
          -5,
          0,
          1.0,
          0.1,
          0,
          5,
          0.1,
          0,
          1.2,
          0,
          15,
          0,
          0,
          0,
          1,
          0,
        ]);
      case StoryFilter.mono:
        return const ColorFilter.matrix([
          0.299,
          0.587,
          0.114,
          0,
          0,
          0.299,
          0.587,
          0.114,
          0,
          0,
          0.299,
          0.587,
          0.114,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]);
      case StoryFilter.sepia:
        return const ColorFilter.matrix([
          0.393,
          0.769,
          0.189,
          0,
          0,
          0.349,
          0.686,
          0.168,
          0,
          0,
          0.272,
          0.534,
          0.131,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]);
      case StoryFilter.vintage:
        return const ColorFilter.matrix([
          1.0,
          0.2,
          0,
          0,
          10,
          0.1,
          0.9,
          0.1,
          0,
          5,
          0,
          0.1,
          0.8,
          0,
          10,
          0,
          0,
          0,
          1,
          0,
        ]);
      case StoryFilter.dramatic:
        return const ColorFilter.matrix([
          1.5,
          0,
          0,
          0,
          -30,
          0,
          1.5,
          0,
          0,
          -30,
          0,
          0,
          1.5,
          0,
          -30,
          0,
          0,
          0,
          1.5,
          0,
        ]);
    }
  }

  /// Preview thumbnail tint
  Color get thumbTint {
    switch (this) {
      case StoryFilter.none:
        return const Color(0x00000000);
      case StoryFilter.vivid:
        return const Color(0x22FF6B6B);
      case StoryFilter.warm:
        return const Color(0x22FFA500);
      case StoryFilter.cool:
        return const Color(0x2200B4D8);
      case StoryFilter.mono:
        return const Color(0x44808080);
      case StoryFilter.sepia:
        return const Color(0x228B4513);
      case StoryFilter.vintage:
        return const Color(0x22D4A574);
      case StoryFilter.dramatic:
        return const Color(0x33000000);
    }
  }
}

class StoryCameraScreen extends ConsumerStatefulWidget {
  const StoryCameraScreen({super.key, required this.onCaptured});
  final Future<bool> Function(XFile, bool, StoryFilter) onCaptured;
  @override
  ConsumerState<StoryCameraScreen> createState() => _StoryCameraScreenState();
}

class _StoryCameraScreenState extends ConsumerState<StoryCameraScreen> {
  bool _busy = false;

  void _leave() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      context.go('/');
    }
  }

  Future<void> _pick({bool video = false, bool gallery = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    AzamanHaptics.toggle();
    try {
      final picker = ImagePicker();
      final file = gallery
          ? await picker.pickMedia(maxWidth: 2160, imageQuality: 92)
          : video
          ? await picker.pickVideo(
              source: ImageSource.camera,
              maxDuration: const Duration(minutes: 2),
            )
          : await picker.pickImage(
              source: ImageSource.camera,
              maxWidth: 2160,
              imageQuality: 92,
            );
      if (!mounted || file == null) return;
      final type = captureType(file);
      if (type == null || await file.length() > 50 * 1024 * 1024) {
        throw const FormatException();
      }
      if (!mounted) return;
      final posted = await widget.onCaptured(
        file,
        type.type == 'video',
        StoryFilter.none,
      );
      if (posted && mounted) _leave();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          azMessage(
            e is FormatException
                ? 'Choose a supported photo or video up to 50 MiB.'
                : 'Could not open media. Check camera access or choose from your library.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _postProduct(BusinessProfile seller) async {
    final posted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => StoreStoryScreen(business: seller, pickFirst: true),
      ),
    );
    if (posted == true && mounted) _leave();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        leading: BackButton(onPressed: _leave),
        title: const Text('New story'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Share a moment',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 28,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Review your story before publishing.',
              style: TextStyle(color: colors.textSecondary),
            ),
            const SizedBox(height: 28),
            if (_busy)
              const LinearProgressIndicator(semanticsLabel: 'Opening media'),
            for (final option in <(IconData, String, String, VoidCallback)>[
              // Somebody with a shop, on a server that takes products.
              if (ref.watch(storySellerProvider) case final seller?)
                (
                  HugeIconsStroke.shoppingBag01,
                  'Post a product',
                  'From ${seller.businessName}, no photo needed',
                  () => _postProduct(seller),
                ),
              (
                HugeIconsStroke.camera01,
                'Take a photo',
                'Add text, drawings or stickers',
                () => _pick(),
              ),
              (
                HugeIconsStroke.video01,
                'Record video',
                'Up to two minutes',
                () => _pick(video: true),
              ),
              (
                HugeIconsStroke.image01,
                'From library',
                'Choose a photo or video',
                () => _pick(gallery: true),
              ),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Material(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(22),
                  child: ListTile(
                    enabled: !_busy,
                    leading: Icon(option.$1, color: colors.accent, size: 28),
                    title: Text(
                      option.$2,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      option.$3,
                      style: TextStyle(color: colors.textSecondary),
                    ),
                    onTap: option.$4,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
