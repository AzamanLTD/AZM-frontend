// lib/widgets/premium_chat_input.dart
// =============================================================================
// Chat composer — three separate shapes on the message area's ground: a
// round glass + menu, a rounded glass text field, and a round accent
// mic / send button. A reply shows as a soft quoted card above them.
// =============================================================================

import 'dart:async';

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/captured_media.dart';
import 'package:azaman/widgets/chat_photo_layout.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart'
    show ImagePickerPlatform;
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/chat/chat_document_selection.dart';
import 'package:azaman/widgets/audio_recorder_button.dart';
import 'package:azaman/widgets/liquid/liquid_dropdown_menu.dart';
import 'package:azaman/widgets/azaman_send_button.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat/chat_motion.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/widgets/chat/message_input_style.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:azaman/widgets/sticker_sheet.dart';
import 'package:azaman/services/chat_drafts.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/az_message.dart';

class PremiumChatInput extends ConsumerStatefulWidget {
  /// An inline correction temporarily replaces the controls. The original
  /// composer keeps its selection, draft and reply while the edit is open.
  final Widget? editBar;
  final ChatMessage? replyTo;
  final VoidCallback? onClearReply;
  final void Function(String text) onSendText;
  final bool Function()? canSendText;
  final ChatDraftSlot? draft;

  /// Sends a photo, video, voice note or document. It is in the chat at once
  /// and goes up from there, so nothing here waits for it.
  final void Function(ChatFileToSend file) onSendFile;

  /// Returns once this file has been handed to the original conversation.
  /// Only the first document carries the reply. A refusal stops the batch.
  final Future<bool> Function(ChatFileToSend file, bool first)? onQueueDocument;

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
    this.editBar,
    this.replyTo,
    this.onClearReply,
    required this.onSendText,
    this.canSendText,
    this.draft,
    required this.onSendFile,
    this.onQueueDocument,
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

class _State extends ConsumerState<PremiumChatInput>
    with WidgetsBindingObserver {
  late TextEditingController _ctrl;
  late FocusNode _focus;
  late bool _hasText;
  late String _lastText;
  Timer? _typingTimer;
  VoiceRecorderController _voice = VoiceRecorderController();
  Timer? _hintTimer;
  bool _showHint = false;

  void _hint() {
    if (!mounted || _hasText || _voice.active || widget.editBar != null) return;
    _hintTimer?.cancel();
    setState(() => _showHint = true);
    _hintTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _showHint = false);
    });
  }

  void _clearHint() {
    _hintTimer?.cancel();
    _showHint = false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachController();
    _focus = widget.focusNode ?? FocusNode();
  }

  // Text composed while the timer was active or the conversation was
  // unconfirmed stays in this composer, even if draft access returns.
  bool _composerOnly = false;

  void _attachController() {
    _ctrl = widget.controller ?? TextEditingController();
    _composerOnly = widget.draft == null && _ctrl.text.isNotEmpty;
    _lastText = _ctrl.text;
    _hasText = _lastText.trim().isNotEmpty;
    _ctrl.addListener(_onTextChanged);
    _restoreDraft();
  }

  void _restoreDraft() {
    final slot = widget.draft;
    if (slot == null) {
      _composerOnly = _ctrl.text.isNotEmpty;
      return;
    }
    // A group controller also drives mentions. Notify its listeners after
    // build, without sending a typing indicator or replacing a newer edit.
    final controller = _ctrl;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || slot != widget.draft || controller != _ctrl) return;
      if (_composerOnly) return;
      if (_ctrl.text.isNotEmpty) {
        slot.store.save(slot.key, _ctrl.value);
        return;
      }
      final saved = slot.store.read(slot.key);
      if (saved == null) return;
      _lastText = saved.text;
      _ctrl.value = saved;
      setState(() => _hasText = saved.text.trim().isNotEmpty);
    });
  }

  @override
  void didUpdateWidget(covariant PremiumChatInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller ||
        widget.draft != oldWidget.draft) {
      _clearHint();
      // A pending hold or native stop must never follow a new conversation.
      _voice.dispose();
      _voice = VoiceRecorderController();
    }
    if (_choosingSticker &&
        (oldWidget.controller != widget.controller ||
            oldWidget.draft != widget.draft ||
            widget.onSendSticker == null ||
            widget.editBar != null ||
            oldWidget.focusNode != widget.focusNode)) {
      _draftVersion++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _closeBoard();
      });
    }
    if (widget.controller != oldWidget.controller ||
        oldWidget.replyTo?.id != widget.replyTo?.id ||
        (oldWidget.editBar == null) != (widget.editBar == null)) {
      _dismissDocumentReview();
    }
    if ((oldWidget.editBar == null) != (widget.editBar == null)) {
      _draftVersion++;
      if (_typingTimer?.isActive ?? false) {
        _typingTimer?.cancel();
        oldWidget.onTypingChanged(false);
      }
    }
    if (widget.controller != oldWidget.controller) {
      _draftVersion++;
      _ctrl.removeListener(_onTextChanged);
      if (oldWidget.controller == null) _ctrl.dispose();
      if (_typingTimer?.isActive ?? false) {
        _typingTimer?.cancel();
        oldWidget.onTypingChanged(false);
      }
      _attachController();
    } else if (oldWidget.draft != widget.draft) {
      _restoreDraft();
    }
    if (widget.focusNode != oldWidget.focusNode) {
      if (oldWidget.focusNode == null) _focus.dispose();
      _focus = widget.focusNode ?? FocusNode();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _returnDelay?.cancel();
    final entry = _entry;
    _entry = null;
    entry?.remove();
    _dismissDocumentReview();
    _ctrl.removeListener(_onTextChanged);
    if (widget.controller == null) _ctrl.dispose();
    if (widget.focusNode == null) _focus.dispose();
    _typingTimer?.cancel();
    _clearHint();
    _voice.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final slot = widget.draft;
    _composerOnly = _ctrl.text.isNotEmpty && (_composerOnly || slot == null);
    if (!_composerOnly) slot?.store.save(slot.key, _ctrl.value);
    // Caret movement and IME composing ranges also notify the controller.
    if (_lastText == _ctrl.text) return;
    _lastText = _ctrl.text;
    final has = _lastText.trim().isNotEmpty;
    if (has) _clearHint();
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

  final _launchKey = GlobalKey();

  void _handleSend() {
    final t = _ctrl.text.trim();
    if (t.isEmpty || widget.canSendText?.call() == false) return;
    final origin = _launchKey.currentContext;
    if (origin != null && azTierOf(context, ref) == AzTier.full) {
      ChatLaunch.fromButton(origin);
    }
    widget.onSendText(t);
    // clear() synchronously tells _onTextChanged to stop typing.
    _ctrl.clear();
  }

  // Native pickers can return after this composer has received a new draft.
  int _draftVersion = 0;
  bool _choosingSticker = false;

  LocalHistoryEntry? _entry;
  Timer? _returnDelay;
  int _boardVersion = 0;
  double _boardHeight = 0;
  bool _returning = false;
  bool _searchBoard = false;
  bool _previewing = false;

  // Scaffold removes the keyboard inset from its body. Read the underlying
  // view instead and fill only the space that the keyboard has vacated.
  double get _ime {
    final view = View.of(context);
    return view.viewInsets.bottom / view.devicePixelRatio;
  }

  @override
  void didChangeMetrics() {
    if (!_choosingSticker || !mounted) return;
    if (_returning) {
      if (_ime >= _boardHeight - 1) {
        _closeBoard();
        return;
      }
      // A slow keyboard may still be moving when the original timeout
      // expires. Keep the unoccupied portion of the tray until it settles.
      _awaitKeyboard();
    }
    setState(() {});
  }

  void _closeBoard() {
    if (!_choosingSticker) return;
    final entry = _entry;
    _entry = null;
    _returnDelay?.cancel();
    setState(() {
      _choosingSticker = _searchBoard = _previewing = _returning = false;
    });
    entry?.remove();
  }

  void _type() {
    if (!_choosingSticker || _returning) return;
    setState(() {
      _searchBoard = false;
      _returning = true;
    });
    _focus.requestFocus();
    _awaitKeyboard();
  }

  void _awaitKeyboard() {
    // Hardware keyboards may never send an inset. A different keyboard may
    // also finish shorter than the one that supplied the tray height.
    _returnDelay?.cancel();
    _returnDelay = Timer(const Duration(milliseconds: 700), () {
      if (mounted && _returning) _closeBoard();
    });
  }

  void _pickSticker() {
    if (_choosingSticker) {
      _type();
      return;
    }
    final height = _ime;
    _boardHeight = height > 0
        ? height
        : (MediaQuery.sizeOf(context).height * .39).clamp(198.0, 336.0);
    _boardVersion = _draftVersion;
    _focus.unfocus();
    final route = ModalRoute.of(context);
    if (route != null) {
      _entry = LocalHistoryEntry(
        onRemove: () {
          if (_entry == null) return;
          _entry = null;
          if (mounted) _closeBoard();
        },
      );
      route.addLocalHistoryEntry(_entry!);
    }
    setState(() => _choosingSticker = true);
  }

  void _insert(String text) {
    if (!_choosingSticker || _boardVersion != _draftVersion) return;
    final value = _ctrl.value;
    final selection = value.selection;
    var start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    if (text.isEmpty && start == end && start > 0) {
      start -= value.text.substring(0, start).characters.last.length;
    }
    _ctrl.value = TextEditingValue(
      text: value.text.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  // Rebuild the clip during keyboard travel, not every sticker tile.
  late final _activeBoard = _makeBoard(true);
  late final _pausedBoard = _makeBoard(false);

  StickerSheet _makeBoard(bool allowTileMotion) => StickerSheet(
    allowTileMotion: allowTileMotion,
    onInput: _insert,
    onPreview: (open) => _previewing = open,
    onSearch: (open) => setState(() => _searchBoard = open),
    onSessionEnded: _closeBoard,
    onStickerSelected: (path, _) {
      if (!_choosingSticker || _boardVersion != _draftVersion) return;
      _closeBoard();
      widget.onSendSticker?.call(path);
    },
  );

  Widget _board() {
    final inset = _ime;
    final remaining = (_boardHeight - inset).clamp(0.0, _boardHeight);
    final height = _searchBoard && remaining < 124 ? 124.0 : remaining;
    return SizedBox(
      key: const ValueKey('chat_sticker_keyboard'),
      height: height,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: _searchBoard ? height : _boardHeight,
          maxHeight: _searchBoard ? height : _boardHeight,
          child: IgnorePointer(
            ignoring: _returning,
            child: !_returning && (inset == 0 || _searchBoard)
                ? _activeBoard
                : _pausedBoard,
          ),
        ),
      ),
    );
  }

  Future<XFile?> _gallery(ImagePicker picker) async {
    final platform = ImagePickerPlatform.instance;
    final android = platform is ImagePickerAndroid ? platform : null;
    final previous = android?.useAndroidPhotoPicker;
    try {
      android?.useAndroidPhotoPicker = true;
      return await picker.pickMedia(
        maxWidth: 2160,
        imageQuality: 88,
        requestFullMetadata: false,
      );
    } finally {
      if (previous != null) android?.useAndroidPhotoPicker = previous;
    }
  }

  bool _choosing = false;
  Future<void> _pickImage(ImageSource source, {bool video = false}) async {
    if (_choosing) return;
    _choosing = true;
    final version = _draftVersion;
    try {
      final picker = ImagePicker();
      final file = source == ImageSource.gallery
          ? await _gallery(picker)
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
      if (file == null || !mounted || version != _draftVersion) return;
      final type = captureType(file);
      if (type == null) throw const FormatException();
      final clip = type.type == 'video';
      if (await file.length() > (clip ? 50 : 10) * 1024 * 1024) {
        throw const FormatException();
      }
      if (!mounted || version != _draftVersion) return;
      var selected = file;
      final send = await confirmChatCapture(
        context,
        file,
        clip,
        onEdited: (edit) => selected = edit,
      );
      if (send != true || !mounted || version != _draftVersion) return;
      // The photo's own shape, so every bubble can be laid out before the
      // picture loads.
      final size = clip
          ? null
          : await measureChatPhoto(await selected.readAsBytes());
      final weight = await selected.length();
      if (weight > (clip ? 50 : 10) * 1024 * 1024) {
        throw const FormatException();
      }
      if (!mounted || version != _draftVersion) return;
      widget.onSendFile(
        ChatFileToSend(
          path: selected.path,
          kind: clip ? MessageKind.video : MessageKind.image,
          mimeType: captureType(selected)!.mimeType,
          size: weight,
          width: size?.width,
          height: size?.height,
        ),
      );
    } catch (e) {
      if (mounted && version == _draftVersion) {
        ScaffoldMessenger.of(context).showSnackBar(
          azMessage(
            e is FormatException
                ? 'Choose a photo up to 10 MB or a video up to 50 MB.'
                : 'Cannot open media. Check camera access or choose from your gallery.',
          ),
        );
      }
    } finally {
      _choosing = false;
    }
  }

  GlobalKey? _reviewButton;

  // The review lives on the navigator, above the account-bound composer.
  // Remove just that review when its conversation goes away.
  void _dismissDocumentReview() {
    final button = _reviewButton;
    if (button == null) return;
    _reviewButton = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = button.currentContext;
      if (ctx == null || !ctx.mounted) return;
      final route = ModalRoute.of(ctx);
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
    });
  }

  Future<void> _pickDocument() async {
    if (_choosing) return;
    _choosing = true;
    final version = _draftVersion;
    final reply = widget.replyTo?.id;
    final queue = widget.onQueueDocument;
    bool active() =>
        mounted &&
        version == _draftVersion &&
        ModalRoute.isCurrentOf(context) != false &&
        TickerMode.valuesOf(context).enabled;
    var started = false;
    var validating = false;
    try {
      final picked = await ref.read(chatDocumentPicker)();
      if (picked == null ||
          picked.isEmpty ||
          !active() ||
          reply != widget.replyTo?.id) {
        return;
      }
      validating = true;
      final files = reviewChatDocuments(picked);
      validating = false;
      if (files.length > 1) {
        if (!mounted) return;
        if (queue == null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(azMessage('Choose one document in this chat.'));
          return;
        }
        final button = _reviewButton = GlobalKey();
        final send = await AzamanConfirmSheet.show(
          context,
          title: 'Send ${files.length} documents?',
          message: files.map((f) => f.caption).join('\n'),
          confirmLabel: 'Send documents',
          confirmKey: button,
          cancelKey: const ValueKey('chat_documents_cancel'),
        );
        if (send != true ||
            _reviewButton != button ||
            !active() ||
            reply != widget.replyTo?.id) {
          return;
        }
        _reviewButton = null;
      }
      if (queue == null) {
        widget.onSendFile(files.single);
        return;
      }
      for (var i = 0; i < files.length; ++i) {
        if (!active()) return;
        started = true;
        if (!await queue(files[i], i == 0)) return;
      }
    } catch (error) {
      if (!mounted || !active()) return;
      final problem = started
          ? 'Sending stopped. Check this chat before sending any remaining documents.'
          : validating && error is FormatException
          ? error.message
          : 'Your documents could not be opened. Try again.';
      ScaffoldMessenger.of(context).showSnackBar(azMessage(problem));
    } finally {
      _reviewButton = null;
      _choosing = false;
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
            tooltip: _choosingSticker ? 'Keyboard' : 'Stickers',
            padding: EdgeInsets.zero,
            onPressed: _pickSticker,
            icon: Icon(
              _choosingSticker
                  ? HugeIconsStroke.keyboard
                  : HugeIconsStroke.smile,
              size: 22,
              color: c.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  /// The composer's shapes share one blur of the messages behind them.
  final BackdropKey _glass = BackdropKey();

  @override
  Widget build(BuildContext context) {
    final tier = azTierOf(context, ref);
    final motion = AzControlMotion.of(context, ref);
    final theme = ref.watch(themeProvider);
    final c = theme.colors;
    final tone = ChatToneScope.maybeOf(context) ?? ChatTone.of(theme);
    final bottom = MediaQuery.of(context).padding.bottom;

    return TapRegion(
      onTapOutside: _choosingSticker
          ? (_) {
              if (!_previewing) _closeBoard();
            }
          : null,
      child: BackdropGroup(
        backdropKey: _glass,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Reply preview ───────────────────────────────────────────────
            // A small quoted card above the composer: who is being replied to
            // and one line of what they said, in a soft glass fill. No side bar.
            if (widget.replyTo != null && widget.editBar == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: ChatReplyPreview(
                  key: const ValueKey('chat_reply_preview'),
                  target: widget.replyTo!,
                  tone: tone,
                  onClose: widget.onClearReply,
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
                !_choosingSticker && bottom > 0 ? bottom + 6 : 14,
              ),
              child: ListenableBuilder(
                listenable: _voice,
                builder: (context, _) {
                  final recording = _voice.active;
                  if (!recording && widget.editBar != null) {
                    return widget.editBar!;
                  }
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
                                icon: HugeIconsStroke.folder01,
                                label: 'Document',
                                onTap: _pickDocument,
                              ),
                              // Unified Send (2026-10-20): Send routes to the
                              // shared composer; Request keeps the audited
                              // transfer-modal request rail. Legacy onTransfer is
                              // retained for other callers.
                              if (widget.onSendMoney != null)
                                LiquidDropdownItem(
                                  icon: HugeIconsStroke.arrowUpRight01,
                                  label: 'Send Money',
                                  onTap: widget.onSendMoney!,
                                ),
                              if (widget.onRequestMoney != null)
                                LiquidDropdownItem(
                                  icon: HugeIconsStroke.arrowDownLeft01,
                                  label: 'Request Money',
                                  onTap: widget.onRequestMoney!,
                                ),
                              if (widget.onTransfer != null)
                                LiquidDropdownItem(
                                  icon: HugeIconsStroke
                                      .arrowDataTransferHorizontal,
                                  label: 'Transfer',
                                  onTap: widget.onTransfer!,
                                ),
                              if (widget.onTickets != null)
                                LiquidDropdownItem(
                                  icon: HugeIconsStroke.ticket01,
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
                                borderRadius: BorderRadius.circular(
                                  _kShape / 2,
                                ),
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
                                        textCapitalization:
                                            TextCapitalization.sentences,
                                        controller: _ctrl,
                                        focusNode: _focus,
                                        onTap: _type,
                                        maxLines: null,
                                        textInputAction:
                                            TextInputAction.newline,
                                        keyboardType: TextInputType.multiline,
                                        style: messageInputStyle(c.textPrimary),
                                        decoration: messageInputDecoration(
                                          hintColor: c.textTertiary,
                                          hasStickerButton:
                                              widget.onSendSticker != null,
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
                        key: _launchKey,
                        width: _kShape,
                        height: _kShape,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            ExcludeSemantics(
                              excluding: _hasText,
                              child: IgnorePointer(
                                ignoring: _hasText,
                                child: AnimatedSwitcher(
                                  key: const ValueKey('chat_composer_switch'),
                                  duration: switch (tier) {
                                    AzTier.full => const Duration(
                                      milliseconds: 180,
                                    ),
                                    AzTier.lite => const Duration(
                                      milliseconds: 120,
                                    ),
                                    AzTier.still => Duration.zero,
                                  },
                                  transitionBuilder: (child, anim) =>
                                      switch (tier) {
                                        AzTier.full => ScaleTransition(
                                          scale: anim,
                                          child: child,
                                        ),
                                        AzTier.lite => FadeTransition(
                                          opacity: anim,
                                          child: child,
                                        ),
                                        AzTier.still => child,
                                      },
                                  child: _hasText
                                      ? const SizedBox.shrink()
                                      : AudioRecorderButton(
                                          key: const ValueKey(
                                            'chat_composer_mic',
                                          ),
                                          size: _kShape,
                                          solid: true,
                                          controller: _voice,
                                          onHint: _hint,
                                          onRecordingStateChanged: (active) {
                                            if (active && _showHint) {
                                              setState(_clearHint);
                                            }
                                          },
                                          onRecorded: (file, duration, peaks) =>
                                              widget.onSendFile(
                                                ChatFileToSend(
                                                  path: file.path,
                                                  kind: MessageKind.audio,
                                                  duration: duration,
                                                  waveformPeaks: peaks,
                                                ),
                                              ),
                                        ),
                                ),
                              ),
                            ),
                            AnimatedScale(
                              key: const ValueKey('voice_logo_motion'),
                              duration: motion.release,
                              curve: motion.curve,
                              scale: recording
                                  ? 0
                                  : _showHint && motion.moving
                                  ? (motion.full ? .92 : .97)
                                  : 1,
                              child: ExcludeSemantics(
                                excluding: !_hasText || recording,
                                child: IgnorePointer(
                                  ignoring: !_hasText || recording,
                                  child: AzamanSendButton(
                                    key: const ValueKey('chat_composer_send'),
                                    ready: _hasText,
                                    animate: tier == AzTier.full,
                                    accentColor: c.accent,
                                    outlineColor: c.onAccent,
                                    fillColor: c.onAccent,
                                    onSend: _handleSend,
                                    isDark: c.isDark,
                                    size: _kShape,
                                    margin: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                            ),
                            if (_showHint && !recording && !_hasText)
                              Positioned(
                                right: 0,
                                bottom: _kShape + 8,
                                child: IgnorePointer(
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Material(
                                      color: c.textPrimary,
                                      borderRadius: BorderRadius.circular(18),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 8,
                                        ),
                                        child: Text(
                                          'Hold to record',
                                          style: TextStyle(
                                            color: c.surface,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (!recording && !_hasText)
                              Positioned(
                                bottom: 6,
                                right: 7,
                                child: IgnorePointer(
                                  child: Icon(
                                    HugeIconsStroke.mic01,
                                    size: 13,
                                    color: c.onAccent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (_choosingSticker) _board(),
          ],
        ),
      ),
    );
  }
}

/// The diameter of the + and mic circles, and the field's resting height.
const double _kShape = 48;

/// The preview stays part of the composer. Expanding only reveals the
/// safe quote, never private plaintext or a copy of disappearing content.
class ChatReplyPreview extends ConsumerStatefulWidget {
  const ChatReplyPreview({
    super.key,
    required this.target,
    required this.tone,
    this.onClose,
  });

  final ChatMessage target;
  final ChatTone tone;
  final VoidCallback? onClose;

  @override
  ConsumerState<ChatReplyPreview> createState() => _ChatReplyPreviewState();
}

class _ChatReplyPreviewState extends ConsumerState<ChatReplyPreview> {
  bool _expanded = false;

  @override
  void didUpdateWidget(ChatReplyPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target.id != widget.target.id ||
        oldWidget.target.localId != widget.target.localId ||
        oldWidget.target.text != widget.target.text) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final removed = target.isDeleted || target.isExpired;
    final sender = removed ? 'Message' : target.senderUsername ?? 'Message';
    final text = removed
        ? 'Message unavailable'
        : target.isEncrypted
        ? ChatMessage.encryptedLabel
        : target.quoteText;
    final ink = widget.tone.header.textPrimary;
    final motion = AzControlMotion.of(context, ref);
    final viewport =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final limit = (viewport * .24).clamp(48.0, 168.0);
    final style = TextStyle(color: ink.withValues(alpha: .72), fontSize: 13);
    return AzGlassSurface(
      tier: AzGlassTier.frosted,
      borderRadius: BorderRadius.circular(18),
      castShadow: false,
      padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) {
                // Reserve the same amount of room for the leading glyph in
                // either state so the text never shifts under the finger.
                final measure =
                    TextPainter(
                      text: TextSpan(
                        style: DefaultTextStyle.of(context).style.merge(style),
                        children: [chatGlyphs(text)],
                      ),
                      textDirection: Directionality.of(context),
                      textScaler: MediaQuery.textScalerOf(context),
                      maxLines: 1,
                      ellipsis: '…',
                    )..layout(
                      maxWidth: (bounds.maxWidth - 26).clamp(
                        0.0,
                        double.infinity,
                      ),
                    );
                final canOpen =
                    !removed &&
                    !target.hasQuoteDeadline &&
                    !target.isEncrypted &&
                    measure.didExceedMaxLines;
                measure.dispose();
                final open = canOpen && _expanded;
                final words = personLabel(
                  text,
                  key: const ValueKey('reply-preview-words'),
                  maxLines: open ? null : 1,
                  overflow: open ? TextOverflow.clip : TextOverflow.ellipsis,
                  style: style,
                );
                final preview = open
                    ? ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: limit),
                        child: SingleChildScrollView(
                          key: ValueKey(('reply-scroll', target.id)),
                          primary: false,
                          child: words,
                        ),
                      )
                    : words;
                return Semantics(
                  button: canOpen,
                  expanded: canOpen ? open : null,
                  hint: canOpen
                      ? (open ? 'Collapse quote' : 'Expand quote')
                      : null,
                  child: GestureDetector(
                    key: const ValueKey('reply-preview-toggle'),
                    behavior: HitTestBehavior.opaque,
                    onTap: canOpen
                        ? () => setState(() => _expanded = !open)
                        : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          if (canOpen)
                            Icon(
                              open
                                  ? HugeIconsStroke.arrowDown01
                                  : HugeIconsStroke.arrowUp01,
                              size: 16,
                              color: widget.tone.accent,
                            )
                          else
                            ExcludeSemantics(
                              child: Text(
                                '💬',
                                style: nativeEmojiStyle.copyWith(fontSize: 18),
                              ),
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                personLabel(
                                  'Replying to $sender',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                if (!motion.moving)
                                  preview
                                else
                                  AnimatedSize(
                                    alignment: AlignmentDirectional.topStart,
                                    duration: motion.selection,
                                    curve: motion.curve,
                                    child: preview,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Semantics(
            button: true,
            label: 'Cancel reply',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
              child: SizedBox.square(
                dimension: 48,
                child: Icon(
                  HugeIconsStroke.cancel01,
                  size: 18,
                  color: ink.withValues(alpha: .55),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
