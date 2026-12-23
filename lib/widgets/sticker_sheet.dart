import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lottie/lottie.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';

const personalStickers = {
  'assets/stickers/static/wave.png': 'Hello',
  'assets/stickers/static/laugh.png': 'Laughing',
  'assets/stickers/static/cool.png': 'Cool',
  'assets/stickers/static/sad.png': 'Sad',
  'assets/stickers/static/thumbsup.png': 'Thumbs up',
  'assets/stickers/static/fire.png': 'Fire',
  'assets/stickers/animated/confetti.json': 'Celebrate',
  'assets/stickers/animated/clap.json': 'Applause',
  'assets/stickers/animated/heart.json': 'Love',
  'assets/stickers/animated/money.json': 'Cedi coin',
};

/// Only bundled artwork can be loaded. The sender cannot choose an arbitrary
/// file, a remote URL or the receiver's motion preference.
class PersonalSticker extends ConsumerWidget {
  const PersonalSticker(this.path, {super.key, this.size = 120});
  final String? path;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asset = switch (path) {
      'assets/stickers/wave.png' ||
      'assets/stickers/wave.json' => 'assets/stickers/static/wave.png',
      _ => path,
    };
    final name = personalStickers[asset];
    if (asset == null || name == null) return const Text('Sticker unavailable');
    final tier = azTierOf(context, ref);
    final moving =
        tier != AzTier.still && !MediaQuery.disableAnimationsOf(context);
    return Semantics(
      image: true,
      label: '$name sticker',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: asset.endsWith('.json')
            ? Lottie.asset(
                asset,
                animate: moving,
                repeat: tier == AzTier.full,
                errorBuilder: (_, __, ___) => Text(name),
              )
            : Image.asset(asset, errorBuilder: (_, __, ___) => Text(name)),
      ),
    );
  }
}

class StickerSheet extends ConsumerWidget {
  final void Function(String assetPath, bool isAnimated) onStickerSelected;
  const StickerSheet({super.key, required this.onStickerSelected});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return SafeArea(
      top: false,
      child: DefaultTabController(
        length: 2,
        child: Container(
          height: 330,
          color: colors.surface,
          child: Column(
            children: [
              TabBar(
                labelColor: colors.textPrimary,
                unselectedLabelColor: colors.textSecondary,
                indicatorColor: colors.accent,
                tabs: const [
                  Tab(height: 52, text: 'Stickers'),
                  Tab(height: 52, text: 'Animated'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    for (final animated in [false, true])
                      GridView.extent(
                        maxCrossAxisExtent: 100,
                        padding: const EdgeInsets.all(12),
                        children: [
                          for (final entry in personalStickers.entries)
                            if (entry.key.endsWith('.json') == animated)
                              IconButton(
                                tooltip: 'Send ${entry.value} sticker',
                                icon: ExcludeSemantics(
                                  child: PersonalSticker(entry.key, size: 72),
                                ),
                                onPressed: () {
                                  Navigator.pop(context);
                                  onStickerSelected(entry.key, animated);
                                },
                              ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
