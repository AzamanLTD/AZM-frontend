import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/services/chat_files.dart';

/// Over a photo, video, voice note or document that is on its way up: how
/// much of it has left, and a way to stop it. It takes the place of the play
/// button or the icon, so the bubble keeps its size when the upload ends.
class ChatUploadRing extends ConsumerWidget {
  const ChatUploadRing({
    super.key,
    required this.localId,
    required this.onCancel,
    required this.ink,
    required this.fill,
    this.size = 48,
  });

  final String localId;
  final VoidCallback onCancel;
  final Color ink;
  final Color fill;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ValueListenableBuilder<double?>(
      valueListenable: ref.read(chatFilesProvider).progressOf(localId),
      builder: (context, part, _) {
        final sent = part ?? 0;
        return Semantics(
          button: true,
          label: part == null
              ? 'Sending. Cancel'
              : 'Sending, ${(sent * 100).round()} percent. Cancel',
          excludeSemantics: true,
          onTap: onCancel,
          child: GestureDetector(
            key: const ValueKey('chat_upload_cancel'),
            behavior: HitTestBehavior.opaque,
            onTap: onCancel,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  TweenAnimationBuilder<double>(
                    // A sliver from the start, so it reads as begun.
                    tween: Tween(end: 0.04 + 0.96 * sent),
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 240),
                    curve: Curves.easeOut,
                    builder: (_, value, __) => SizedBox.square(
                      dimension: size - 8,
                      child: CircularProgressIndicator(
                        value: value,
                        strokeWidth: 2.5,
                        strokeCap: StrokeCap.round,
                        color: ink,
                        backgroundColor: ink.withValues(alpha: 0.24),
                      ),
                    ),
                  ),
                  Icon(HugeIconsStroke.cancel01, size: size * 0.38, color: ink),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
