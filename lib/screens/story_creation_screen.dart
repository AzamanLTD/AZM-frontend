import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/theme_provider.dart';
import '../providers/story_provider.dart';
import '../widgets/azaman_confirm_sheet.dart';
import '../widgets/captured_media.dart';
import '../widgets/stories/story_audience.dart';
import 'package:image_picker/image_picker.dart';
import 'story_publish.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Posts a photo or video with a caption. It offers only what the server
/// accepts here; boosting happens on a story that is already posted.
class StoryCreationScreen extends ConsumerStatefulWidget {
  final File mediaFile;
  final bool isVideo;

  const StoryCreationScreen({
    super.key,
    required this.mediaFile,
    required this.isVideo,
  });

  @override
  ConsumerState<StoryCreationScreen> createState() =>
      _StoryCreationScreenState();
}

class _StoryCreationScreenState extends ConsumerState<StoryCreationScreen> {
  final TextEditingController _captionController = TextEditingController();
  late final XFile _media = XFile(widget.mediaFile.path);
  bool _ready = false;
  bool _isUploading = false;
  bool _posted = false;
  bool _asking = false;
  String? _notice;

  /// Kept for close friends.
  bool _closeOnly = false;

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (_isUploading || _asking) return;
    if (_captionController.text.trim().isNotEmpty) {
      _asking = true;
      final leave = await AzamanConfirmSheet.show(
        context,
        title: 'Discard this story?',
        message: 'Your caption will be lost.',
        confirmLabel: 'Discard',
        cancelLabel: 'Keep editing',
        destructive: true,
      );
      _asking = false;
      if (leave != true) return;
    }
    if (!mounted) return;
    // pop, not maybePop: PopScope would send maybePop back here.
    Navigator.of(context).pop();
  }

  Future<void> _uploadStory() async {
    if (!_ready || _isUploading || _asking) return;
    setState(() {
      _isUploading = true;
      _notice = null;
    });
    try {
      final upload = await readStoryMedia(_media, video: widget.isVideo);
      if (!mounted) return;
      // The outbox owns the story from here, shows it in the member's own ring
      // and says there what became of it.
      ref
          .read(storyOutboxProvider)
          .post(
            upload.meant(closeFriends: _closeOnly),
            video: widget.isVideo,
            caption: _captionController.text,
            path: widget.isVideo ? _media.path : null,
          );
    } on StoryPublishFailure catch (failure) {
      _uploadFailed(failure);
      return;
    } catch (_) {
      _uploadFailed(
        const StoryPublishFailure(
          'This file could not be read, so nothing was sent.',
        ),
      );
      return;
    }
    setState(() => _posted = true);
    Navigator.of(context).pop();
  }

  void _uploadFailed(StoryPublishFailure failure) {
    if (!mounted) return;
    setState(() {
      _isUploading = false;
      _notice = '${failure.message} Your work is still here.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final notice = _notice;

    return PopScope<Object?>(
      // Always asked: the caption changes without rebuilding this screen.
      canPop: _posted,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: AbsorbPointer(
        absorbing: _isUploading,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(
                          HugeIconsStroke.cancel01,
                          color: Colors.white,
                        ),
                        onPressed: _leave,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: StoryAudiencePill(
                            closeOnly: _closeOnly,
                            onChanged: (on) => setState(() => _closeOnly = on),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Shown whole, as the story viewer shows it.
                Expanded(
                  child: SizedBox.expand(
                    child: CapturedMedia(
                      file: _media,
                      video: widget.isVideo,
                      onReady: () {
                        if (mounted) setState(() => _ready = true);
                      },
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (notice != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            notice,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              height: 1.35,
                            ),
                          ),
                        ),
                      TextField(
                        textCapitalization: TextCapitalization.sentences,
                        controller: _captionController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          hintText: 'Add a caption...',
                          hintStyle: TextStyle(color: Colors.white70),
                          border: InputBorder.none,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colors.accent,
                            foregroundColor:
                                colors.accent.computeLuminance() > .179
                                ? Colors.black
                                : Colors.white,
                            disabledBackgroundColor: Colors.white24,
                            disabledForegroundColor: Colors.white70,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: _ready && !_isUploading
                              ? _uploadStory
                              : null,
                          child: Text(
                            _isUploading ? 'Getting ready...' : 'Post Story',
                            style: const TextStyle(fontWeight: FontWeight.bold),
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
      ),
    );
  }
}
