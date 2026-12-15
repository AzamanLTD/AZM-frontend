// lib/widgets/premium_chat_input.dart
// =============================================================================
// Chat composer — three separate shapes on the message area's ground: a
// round glass + menu, a rounded glass text field, and a round accent
// mic / send button. A reply shows as a soft quoted card above them.
// =============================================================================

import 'dart:async';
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
  })
  onSendMedia;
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

  Future<void> _pickImage(ImageSource source) async {
    final file = await ImagePicker().pickImage(
      source: source,
      imageQuality: 80,
    );
    if (file == null) return;
    setState(() {
      _isUploading = true;
      _uploadProgress = 0;
    });
    try {
      final r = await ChatMediaService.instance.uploadImage(File(file.path));
      widget.onSendMedia(
        mediaUrl: r.url,
        mediaType: 'image',
        messageType: 'IMAGE',
        mimeType: r.mimeType,
        size: r.size,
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

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final c = theme.colors;
    final tone = ChatToneScope.maybeOf(context) ?? ChatTone.of(theme);
    final bottom = MediaQuery.of(context).padding.bottom;

    return Column(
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
              text: widget.replyTo!.text,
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

        // ── Money pills (Revolut): Request and Send, one tap from the field.
        // Drawn only when the caller offers the action, so anything held back
        // (the launch edition) simply is not here.
        ListenableBuilder(
          listenable: _voice,
          builder: (context, _) =>
              (!_hasText &&
                  !_voice.active &&
                  (widget.onRequestMoney != null || widget.onSendMoney != null))
              ? Padding(
                  key: const ValueKey('chat_money_pills'),
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Row(
                    children: [
                      if (widget.onRequestMoney != null)
                        _MoneyPill(
                          label: 'Request',
                          icon: Icons.call_received_rounded,
                          filled: false,
                          colors: c,
                          onTap: widget.onRequestMoney!,
                        ),
                      if (widget.onRequestMoney != null &&
                          widget.onSendMoney != null)
                        const SizedBox(width: 8),
                      if (widget.onSendMoney != null)
                        _MoneyPill(
                          label: 'Send',
                          icon: Icons.north_east_rounded,
                          filled: true,
                          colors: c,
                          onTap: widget.onSendMoney!,
                        ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),

        // ── Composer: three separate shapes ──────────────────────────────
        // A round glass + (attachments and money), a rounded glass field,
        // and a round accent mic (or send, once there is text). They sit
        // apart on the ground instead of sharing one long pill.
        Padding(
          padding: EdgeInsets.fromLTRB(12, 6, 12, bottom > 0 ? bottom + 6 : 14),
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
                            icon: Icons.camera_alt_outlined,
                            label: 'Camera',
                            onTap: () => _pickImage(ImageSource.camera),
                          ),
                          LiquidDropdownItem(
                            icon: Icons.image_outlined,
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
                                child: TextField(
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
                                    hintStyle: TextStyle(
                                      color: c.textTertiary,
                                      fontSize: 15,
                                    ),
                                    isDense: true,
                                    filled: false,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 12,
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
                                      final r = await ChatMediaService.instance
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
                                        waveformPeaks: r.waveformPeaks ?? peaks,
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

/// A quick money action above the composer: 36 high, fully round.
class _MoneyPill extends StatelessWidget {
  const _MoneyPill({
    required this.label,
    required this.icon,
    required this.filled,
    required this.colors,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool filled;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = filled ? colors.accent : Colors.transparent;
    final ink = filled ? colors.onAccent : colors.accent;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: fill,
        shape: StadiumBorder(
          side: BorderSide(
            color: filled
                ? Colors.transparent
                : colors.accent.withValues(alpha: 0.5),
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: ink),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
