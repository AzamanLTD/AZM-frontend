// lib/widgets/premium_chat_input.dart
// =============================================================================
// Chat composer — three separate shapes on the message area's ground: a
// round glass + menu, a rounded glass text field, and a round accent
// mic / send button. A reply shows as a soft quoted card above them.
// =============================================================================

import 'dart:async';

import 'package:azaman/widgets/captured_media.dart';
import 'package:azaman/widgets/chat_photo_layout.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/widgets/audio_recorder_button.dart';
import 'package:azaman/widgets/liquid/liquid_dropdown_menu.dart';
import 'package:azaman/widgets/azaman_send_button.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:azaman/widgets/sticker_sheet.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class PremiumChatInput extends ConsumerStatefulWidget {
  final ChatMessage? replyTo;
  final VoidCallback? onClearReply;
  final void Function(String text) onSendText;
  final void Function({
    required String mediaUrl,
    required String mediaType,
    required String messageType,
    String? mimeType,
    int? size,
    int? duration,
    List<int>? waveformPeaks,
    Map<String, dynamic>? linkPreview,
    String? caption,
    int? width,
    int? height,
  })
  onSendMedia;

  /// Sends the chosen sticker. Null hides the sticker button: only personal
  /// friend and group chats take stickers.
  final void Function(String assetPath)? onSendSticker;
  final void Function(bool isTyping) onTypingChanged;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final VoidCallback? onTransfer;
  final VoidCallback? onSendMoney;
  final VoidCallback? onRequestMoney;
  final VoidCallback? onTickets;

  const PremiumChatInput({
    super.key,
    this.replyTo,
    this.onClearReply,
    required this.onSendText,
    required this.onSendMedia,
    this.onSendSticker,
    required this.onTypingChanged,
    this.controller,
    this.focusNode,
    this.onTransfer,
    this.onSendMoney,
    this.onRequestMoney,
    this.onTickets,
  });

  @override
  ConsumerState<PremiumChatInput> createState() => _State();
}

class _State extends ConsumerState<PremiumChatInput> {
  late TextEditingController _ctrl;
  late FocusNode _focus;
  bool _hasText = false;
  bool _isUploading = false;
  double _uploadProgress = 0;
  Timer? _typingTimer;
  final VoiceRecorderController _voice = VoiceRecorderController();

  @override
  void initState() {
    super.initState();
    _ctrl = widget.controller ?? TextEditingController();
    _focus = widget.focusNode ?? FocusNode();
    _ctrl.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onTextChanged);
    if (widget.controller == null) _ctrl.dispose();
    if (widget.focusNode == null) _focus.dispose();
    _typingTimer?.cancel();
    _voice.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final has = _ctrl.text.trim().isNotEmpty;
    if (has != _hasText) setState(() => _hasText = has);
    if (has) {
      widget.onTypingChanged(true);
      _typingTimer?.cancel();
      _typingTimer = Timer(const Duration(seconds: 3), () {
        widget.onTypingChanged(false);
      });
    } else {
      _typingTimer?.cancel();
      widget.onTypingChanged(false);
    }
  }

  void _handleSend() {
    final t = _ctrl.text.trim();
    if (t.isEmpty) return;
    widget.onSendText(t);
    _ctrl.clear();
    _typingTimer?.cancel();
    widget.onTypingChanged(false);
  }

  bool _choosingSticker = false;

  /// One sticker per opening of the sheet, sent once the sheet has closed.
  Future<void> _pickSticker() async {
    if (_choosingSticker) return;
    _choosingSticker = true;
    String? picked;
    try {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: false,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) =>
            StickerSheet(onStickerSelected: (path, _) => picked ??= path),
      );
    } finally {
      _choosingSticker = false;
    }
    final path = picked;
    if (path != null && mounted) widget.onSendSticker?.call(path);
  }

  bool _choosing = false;
  Future<void> _pickImage(ImageSource source, {bool video = false}) async {
    if (_choosing || _isUploading) return;
    _choosing = true;
    try {
      final picker = ImagePicker();
      final file = source == ImageSource.gallery
          ? await picker.pickMedia(maxWidth: 2160, imageQuality: 88)
          : video
          ? await picker.pickVideo(
              source: source,
              maxDuration: const Duration(minutes: 2),
            )
          : await picker.pickImage(
              source: source,
              maxWidth: 2160,
              imageQuality: 88,
            );
      if (file == null || !mounted) return;
      final type = captureType(file);
      if (type == null) throw const FormatException();
      final clip = type.type == 'video';
      if (await file.length() > (clip ? 50 : 10) * 1024 * 1024) {
        throw const FormatException();
      }
      if (!mounted) return;
      final send = await confirmChatCapture(context, file, clip);
      if (send != true || !mounted) return;
      setState(() {
        _isUploading = true;
        _uploadProgress = 0;
      });
      final bytes = await file.readAsBytes();
      final r = await ChatMediaService.instance.uploadCapture(
        bytes,
        name: file.name,
        type: type,
      );
      if (!mounted) return;
      if (r.url.isEmpty) throw StateError('Upload was not confirmed');
      // The photo's own shape, so every bubble can be laid out before the
      // picture loads: the upload's measurement, else the bytes we hold.
      final size = (r.width != null && r.height != null)
          ? (width: r.width!, height: r.height!)
          : (clip ? null : await measureChatPhoto(bytes));
      if (!mounted) return;
      widget.onSendMedia(
        mediaUrl: r.url,
        mediaType: type.type,
        messageType: clip ? 'VIDEO' : 'IMAGE',
        mimeType: r.mimeType,
        size: r.size,
        width: size?.width,
        height: size?.height,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is FormatException
                  ? 'Choose a photo up to 10 MiB or a video up to 50 MiB.'
                  : _isUploading
                  ? 'Upload failed. Try again.'
                  : 'Cannot open media. Check camera access or choose from your gallery.',
            ),
          ),
        );
      }
    } finally {
      _choosing = false;
      if (mounted && _isUploading) setState(() => _isUploading = false);
    }
  }

  Future<void> _pickDocument() async {
    final result = await FilePicker.platform.pickFiles(withData: false);
    if (result == null || result.files.isEmpty) return;
    final path = result.files.first.path;
    if (path == null) return;
    setState(() {
      _isUploading = true;
      _uploadProgress = 0;
    });
    try {
      final r = await ChatMediaService.instance.uploadDocument(File(path));
      widget.onSendMedia(
        mediaUrl: r.url,
        mediaType: 'document',
        messageType: 'DOCUMENT',
        mimeType: r.mimeType,
        size: r.size,
        // The message has no field of its own for a file name; it travels as
        // the caption (see documentName).
        caption: r.filename ?? result.files.first.name,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Upload failed. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  /// The sticker button sits inside the field, at its end, so the composer
  /// keeps its three shapes. It has its own 48 dp target.
  Widget _withStickerButton(AzamanColors c, Widget field) {
    if (widget.onSendSticker == null) return field;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          // One line of text stays centred in the resting height.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _kShape),
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: field,
            ),
          ),
        ),
        SizedBox.square(
          key: const ValueKey('chat_composer_sticker'),
          dimension: _kShape,
          child: IconButton(
            tooltip: 'Stickers',
            padding: EdgeInsets.zero,
            onPressed: _pickSticker,
            icon: Icon(HugeIconsStroke.smile, size: 22, color: c.textSecondary),
          ),
        ),
      ],
    );
  }

  /// The composer's shapes share one blur of the messages behind them.
  final BackdropKey _glass = BackdropKey();

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final c = theme.colors;
    final tone = ChatToneScope.maybeOf(context) ?? ChatTone.of(theme);
    final bottom = MediaQuery.of(context).padding.bottom;

    return BackdropGroup(
      backdropKey: _glass,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Reply preview ───────────────────────────────────────────────
          // A small quoted card above the composer: who is being replied to
          // and one line of what they said, in a soft glass fill. No side bar.
          if (widget.replyTo != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: ChatReplyPreview(
                key: const ValueKey('chat_reply_preview'),
                senderName: widget.replyTo!.senderUsername ?? 'Message',
                text: widget.replyTo!.quoteText,
                tone: tone,
                onClose: widget.onClearReply,
              ),
            ),
          // ── Upload progress bar ──────────────────────────────────────────
          if (_isUploading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: _uploadProgress > 0 ? _uploadProgress : null,
                  backgroundColor: tone.systemFill,
                  valueColor: AlwaysStoppedAnimation<Color>(tone.accent),
                  minHeight: 2,
                ),
              ),
            ),

          // ── Composer: three separate shapes ──────────────────────────────
          // A round glass + (attachments and money), a rounded glass field,
          // and a round accent mic (or send, once there is text). They sit
          // apart on the ground instead of sharing one long pill.
          Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              6,
              12,
              bottom > 0 ? bottom + 6 : 14,
            ),
            child: ListenableBuilder(
              listenable: _voice,
              builder: (context, _) {
                final recording = _voice.active;
                return Row(
                  key: const ValueKey('chat_composer_row'),
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // ── Attach (plus) button ── (out of the way while recording)
                    if (!recording)
                      KeyedSubtree(
                        key: const ValueKey('chat_composer_plus'),
                        child: LiquidDropdownMenu(
                          colors: c,
                          size: _kShape,
                          glass: true,
                          items: [
                            LiquidDropdownItem(
                              icon: HugeIconsStroke.camera01,
                              label: 'Camera',
                              onTap: () => _pickImage(ImageSource.camera),
                            ),
                            LiquidDropdownItem(
                              icon: HugeIconsStroke.video01,
                              label: 'Record video',
                              onTap: () =>
                                  _pickImage(ImageSource.camera, video: true),
                            ),
                            LiquidDropdownItem(
                              icon: HugeIconsStroke.image01,
                              label: 'Gallery',
                              onTap: () => _pickImage(ImageSource.gallery),
                            ),
                            LiquidDropdownItem(
                              icon: Icons.folder_outlined,
                              label: 'Document',
                              onTap: _pickDocument,
                            ),
                            // Unified Send (2026-10-20): Send routes to the
                            // shared composer; Request keeps the audited
                            // transfer-modal request rail. Legacy onTransfer is
                            // retained for other callers.
                            if (widget.onSendMoney != null)
                              LiquidDropdownItem(
                                icon: Icons.north_east_rounded,
                                label: 'Send Money',
                                onTap: widget.onSendMoney!,
                              ),
                            if (widget.onRequestMoney != null)
                              LiquidDropdownItem(
                                icon: Icons.call_received_rounded,
                                label: 'Request Money',
                                onTap: widget.onRequestMoney!,
                              ),
                            if (widget.onTransfer != null)
                              LiquidDropdownItem(
                                icon: Icons.compare_arrows_rounded,
                                label: 'Transfer',
                                onTap: widget.onTransfer!,
                              ),
                            if (widget.onTickets != null)
                              LiquidDropdownItem(
                                icon: Icons.confirmation_number_outlined,
                                label: 'Tickets',
                                onTap: widget.onTickets!,
                              ),
                          ],
                        ),
                      ),
                    if (!recording) const SizedBox(width: 8),
                    // ── Text field, or the recording strip in its place ──
                    Expanded(
                      child: recording
                          ? VoiceRecordingStrip(
                              controller: _voice,
                              colors: c,
                              height: _kShape,
                            )
                          : AzGlassSurface(
                              key: const ValueKey('chat_composer_field'),
                              tier: AzGlassTier.frosted,
                              borderRadius: BorderRadius.circular(_kShape / 2),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: _kShape,
                                  maxHeight: 120,
                                ),
                                // heightFactor 1: the field grows with its text
                                // (up to the cap) instead of filling the cap.
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  heightFactor: 1,
                                  child: _withStickerButton(
                                    c,
                                    TextField(
                                      controller: _ctrl,
                                      focusNode: _focus,
                                      maxLines: null,
                                      textInputAction: TextInputAction.newline,
                                      keyboardType: TextInputType.multiline,
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontSize: 15,
                                        height: 1.35,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: 'Message',
                                        hintMaxLines: 1,
                                        hintStyle: TextStyle(
                                          color: c.textTertiary,
                                          fontSize: 15,
                                        ),
                                        isDense: true,
                                        filled: false,
                                        // The sticker button's own margin takes
                                        // the place of the right inset.
                                        contentPadding: EdgeInsets.fromLTRB(
                                          18,
                                          12,
                                          widget.onSendSticker == null ? 18 : 2,
                                          12,
                                        ),
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(width: 8),
                    // ── Send / Voice button ──
                    SizedBox(
                      width: _kShape,
                      height: _kShape,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        transitionBuilder: (child, anim) =>
                            ScaleTransition(scale: anim, child: child),
                        child: _hasText
                            ? AzamanSendButton(
                                key: const ValueKey('chat_composer_send'),
                                accentColor: c.accent,
                                outlineColor: c.onAccent,
                                fillColor: c.onAccent,
                                onSend: _handleSend,
                                isDark: c.isDark,
                                size: _kShape,
                                margin: EdgeInsets.zero,
                              )
                            : AudioRecorderButton(
                                key: const ValueKey('chat_composer_mic'),
                                size: _kShape,
                                solid: true,
                                controller: _voice,
                                onRecorded:
                                    (
                                      File file,
                                      int duration,
                                      List<int> peaks,
                                    ) async {
                                      final messenger = ScaffoldMessenger.of(
                                        context,
                                      );
                                      setState(() => _isUploading = true);
                                      try {
                                        final r = await ChatMediaService
                                            .instance
                                            .uploadAudio(
                                              file,
                                              durationSeconds: duration,
                                              waveformPeaks: peaks,
                                            );
                                        widget.onSendMedia(
                                          mediaUrl: r.url,
                                          mediaType: 'audio',
                                          messageType: 'AUDIO',
                                          mimeType: r.mimeType,
                                          duration: r.duration ?? duration,
                                          waveformPeaks:
                                              r.waveformPeaks ?? peaks,
                                        );
                                      } catch (e) {
                                        if (mounted) {
                                          messenger.showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Voice upload failed.',
                                              ),
                                            ),
                                          );
                                        }
                                      } finally {
                                        if (mounted) {
                                          setState(() => _isUploading = false);
                                        }
                                      }
                                    },
                              ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The diameter of the + and mic circles, and the field's resting height.
const double _kShape = 48;

/// The message being replied to, shown above the composer: the sender's
/// name and one line of the message in a soft glass card, with a close
/// button. Deliberately no coloured side bar.
class ChatReplyPreview extends StatelessWidget {
  const ChatReplyPreview({
    super.key,
    required this.senderName,
    required this.text,
    required this.tone,
    this.onClose,
  });

  final String senderName;
  final String text;
  final ChatTone tone;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final ink = tone.header.textPrimary;
    return AzGlassSurface(
      tier: AzGlassTier.frosted,
      borderRadius: BorderRadius.circular(18),
      castShadow: false,
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        children: [
          Icon(HugeIconsSolid.arrowTurnBackward, size: 16, color: tone.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Replying to $senderName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink.withValues(alpha: 0.62),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: 'Cancel reply',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onClose,
              child: SizedBox(
                width: 36,
                height: 36,
                child: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: ink.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
