// =============================================================================
// VOICE NOTES — hold the mic to record (rebuilt 2026-12-15)
//
// Behaves like WhatsApp and Signal:
//   * PRESS AND HOLD the mic: a short haptic, recording starts at once (after
//     a ~120 ms hold that tells a tap from a hold), the composer's field
//     becomes a recording strip with a pulsing dot, the timer and a live
//     waveform;
//   * SLIDE LEFT to cancel: the "Slide to cancel" hint follows the finger,
//     turns red at the threshold with a tick, and releasing there discards the
//     note;
//   * SLIDE UP to lock: a lock pill above the mic fills as you rise, a firm
//     haptic confirms; the finger can then lift, the strip shows Cancel and the
//     mic becomes Send;
//   * RELEASE to send (when not cancelled or locked). Notes under 0.7 s are
//     taken for accidents and dropped.
//
// What was wrong before (found 2026-12-15):
//   * recording started inside an async gesture callback (permission, temp
//     directory, recorder start). Lifting the finger before that finished
//     found nothing to stop, and the recorder then started anyway and ran
//     with no finger on it. Release is now remembered and honoured the moment
//     the recorder is up;
//   * the strip was a small floating pill over an emptied composer (the field
//     was hidden, not replaced), and the whole strip slid with the finger. The
//     strip now takes the field's place at full width and only the hint moves;
//   * the long-press recogniser needed half a second before anything happened;
//   * on the web build the temp directory is unavailable, so nothing happened
//     and nothing was said. The web build now runs the same interface with a
//     simulated recorder (no microphone is used, nothing is sent) so the
//     gesture can be walked in a browser.
//
// The recorder's `onAmplitudeChanged` stream feeds up to 50 waveform buckets,
// matching the backend `waveformPeaks` contract.
// =============================================================================

import 'package:azaman/services/chat_sounds.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_control_motion.dart';

/// Callback fired when a successful recording finishes. The file is on
/// the local filesystem; the caller uploads it via
/// `ChatMediaService.uploadAudio()` and includes the resulting URL +
/// duration + waveform peaks in their `sendMessage` body.
typedef OnAudioRecorded =
    void Function(File file, int durationSeconds, List<int> waveformPeaks);

/// Holds the state of one voice note and runs the recorder. The mic button
/// feeds it gestures; the composer (or the button itself) draws it.
class VoiceRecorderController extends ChangeNotifier {
  VoiceRecorderController({
    this.onRecorded,
    this.onMessage,
    AudioRecorder? recorder,
    Future<File> Function()? prepareFile,
  }) : _recorder = recorder,
       _prepareFile = prepareFile ?? _temporaryFile;

  final Future<File> Function() _prepareFile;

  static Future<File> _temporaryFile() async {
    final dir = await getTemporaryDirectory();
    return File(
      p.join(dir.path, 'voice-${DateTime.now().microsecondsSinceEpoch}.m4a'),
    );
  }

  /// Set by the button; called with the finished note.
  OnAudioRecorded? onRecorded;

  /// A short line for the user ("Microphone permission required").
  void Function(String message)? onMessage;

  /// Slide this far left to cancel, this far up to lock (logical pixels).
  static const double cancelDx = -90;
  static const double lockDy = -70;

  /// Shorter than this counts as an accidental tap.
  static const Duration minimum = Duration(milliseconds: 700);

  AudioRecorder? _recorder;
  bool _recording = false;
  bool _starting = false;
  bool _finishing = false;
  bool _interrupted = false;
  bool _discard = false;
  bool _cancelling = false;
  bool _locked = false;
  bool _disposed = false;
  Duration _elapsed = Duration.zero;
  File? _file;
  File? _draft;
  double _dx = 0;
  double _dy = 0;
  final List<int> _peaks = <int>[];
  StreamSubscription<Amplitude>? _ampSub;
  StreamSubscription<RecordState>? _stateSub;
  Timer? _tick;

  /// True while a note is being recorded (also true from the first press until
  /// the recorder is up, so the composer swaps at once).
  bool get active => _recording || _starting || _finishing || hasDraft;
  bool get hasDraft => _draft != null;
  bool get recording => _recording;
  bool get locked => _locked || hasDraft;
  bool get cancelling => _cancelling;
  Duration get elapsed => _elapsed;
  double get dragDx => _dx;
  double get dragDy => _dy;
  List<int> get peaks => List<int>.unmodifiable(_peaks);

  /// 0..1: how far the finger has risen towards the lock.
  double get lockProgress => (_dy / lockDy).clamp(0.0, 1.0);

  /// 0..1: how far the finger has slid towards cancel.
  double get cancelProgress => (_dx / cancelDx).clamp(0.0, 1.0);

  void _emit() {
    ChatSounds.setBusy(
      this,
      !_disposed && (_starting || _finishing || _recording),
    );
    if (!_disposed) notifyListeners();
  }

  /// The finger is down and held. Starts the recorder.
  Future<void> begin() async {
    if (_disposed || active) return;
    _starting = true;
    _interrupted = false;
    _discard = false;
    _cancelling = false;
    _locked = false;
    _dx = 0;
    _dy = 0;
    _peaks.clear();
    _elapsed = Duration.zero;
    _emit();

    if (!kIsWeb) {
      final recorder = _recorder ??= AudioRecorder();
      try {
        if (!await recorder.hasPermission()) {
          await _abortStart('Microphone permission required');
          AzamanHaptics.warn();
          return;
        }
        if (_startAbandoned) {
          await _abortStart();
          return;
        }
        final file = await _prepareFile();
        _file = file;
        if (_startAbandoned) {
          await _abortStart();
          return;
        }
        _stateSub = recorder.onStateChanged().listen((state) {
          if (state == RecordState.pause ||
              (state == RecordState.stop && _recording)) {
            unawaited(interrupt());
          }
        }, onError: (_) => unawaited(interrupt()));
        try {
          await recorder.start(
            const RecordConfig(
              encoder: AudioEncoder.aacLc,
              bitRate: 96000,
              sampleRate: 44100,
            ),
            path: file.path,
          );
        } catch (_) {
          if (_startAbandoned) {
            await _stop();
            await _abortStart();
            return;
          }
          await recorder.start(const RecordConfig(), path: file.path);
        }
      } catch (_) {
        if (_file != null) await _stop();
        await _abortStart('Could not start recording');
        return;
      }
    }
    if (_startAbandoned) {
      await _stop();
      await _abortStart();
      return;
    }

    _starting = false;
    _recording = true;
    AzamanHaptics.confirm();
    _tick = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!_recording) return;
      _elapsed = Duration(milliseconds: 100 * timer.tick);
      // The microphone's own stream drives the bars; on the simulated
      // recorder (web) or when the stream stalls a gentle synthetic level
      // keeps the waveform alive.
      final due = (_elapsed.inMilliseconds / 150).floor();
      if (kIsWeb && _peaks.length < due) {
        _pushPeak(
          22 +
              (math.sin(_elapsed.inMilliseconds / 170) * 18).abs().round() +
              (_elapsed.inMilliseconds * 7 % 23),
        );
      }
      _emit();
    });
    if (!kIsWeb) {
      _ampSub = _recorder!
          .onAmplitudeChanged(const Duration(milliseconds: 150))
          .listen((amp) {
            // amp.current is dBFS, about -160..0; map -60..0 to 0..100.
            final db = amp.current.isFinite ? amp.current : -60.0;
            _pushPeak(((db + 60) / 60 * 100).clamp(0, 100).round());
          }, onError: (_) => unawaited(interrupt()));
    }
    _emit();
  }

  void _pushPeak(int pct) {
    if (_peaks.length >= 50) _peaks.removeAt(0);
    _peaks.add(pct);
  }

  bool get _startAbandoned => _interrupted || _discard || _disposed;

  // Cancelling detaches callbacks synchronously. The recorder owns both
  // broadcast streams, so their cleanup must not hold the composer open.
  void _detachStreams() {
    unawaited(_ampSub?.cancel().catchError((Object _) {}));
    unawaited(_stateSub?.cancel().catchError((Object _) {}));
    _ampSub = null;
    _stateSub = null;
  }

  Future<void> _abortStart([String? message]) async {
    _detachStreams();
    await _delete(_file);
    _file = null;
    _starting = false;
    _cancelling = false;
    _recording = false;
    if (_disposed) await _disposeRecorder();
    _emit();
    if (!_disposed && message != null) onMessage?.call(message);
  }

  /// The finger moved by ([dx], [dy]) from where it went down.
  void drag(double dx, double dy) {
    if (_locked) return;
    // A slow permission or native start must never lose a cancel swipe.
    // Locking, however, requires an active microphone.
    if (_starting && dx <= cancelDx && dx.abs() >= dy.abs()) {
      _discard = true;
      _cancelling = true;
      _emit();
      return;
    }
    if (!_recording) return;
    _dx = math.min(dx, 0);
    _dy = math.min(dy, 0);
    final wasCancelling = _cancelling;
    // Whichever axis the finger is mostly travelling along wins.
    final horizontal = dx.abs() >= dy.abs();
    _cancelling = horizontal && dx <= cancelDx;
    if (_cancelling && !wasCancelling) HapticFeedback.selectionClick();
    if (!horizontal && dy <= lockDy) {
      _locked = true;
      _cancelling = false;
      _dx = 0;
      _dy = 0;
      HapticFeedback.heavyImpact();
    }
    _emit();
  }

  /// The finger lifted. Sends, cancels or (when locked) keeps recording.
  Future<void> release() async {
    if (_starting && !_recording) {
      _discard = true;
      return;
    }
    if (!_recording || _locked) return;
    await _finish(send: !_cancelling);
  }

  /// An interruption never resumes the microphone. Only a new, explicit tap
  /// can send a completed draft. This also covers a release racing stop().
  Future<void> interrupt() async {
    if (_disposed || !active || hasDraft) return;
    _interrupted = true;
    if (_recording) await _finish(send: !_cancelling);
  }

  Future<void> send() async {
    if (_disposed || !locked || _finishing) return;
    if (hasDraft) _interrupted = false;
    await _finish(send: true);
  }

  Future<void> cancel() async {
    _discard = true;
    await _finish(send: false);
  }

  Future<bool> _stop() async {
    final recorder = _recorder;
    if (recorder == null) return false;
    try {
      await recorder.stop();
      return true;
    } catch (_) {
      // Do not submit a partial file if the native recorder failed to stop.
      try {
        await recorder.cancel();
      } catch (_) {}
      await _disposeRecorder();
      return false;
    }
  }

  Future<void> _finish({required bool send}) async {
    if (_finishing || (!_recording && !hasDraft)) return;
    _finishing = true;
    final wasRecording = _recording;
    _recording = false;
    _tick?.cancel();
    final file = _draft ?? _file;
    _draft = null;
    final duration = _elapsed;
    final peaks = List<int>.of(_peaks);
    final stopped = !wasRecording || await _stop();
    _detachStreams();
    _locked = false;
    _cancelling = false;
    _dx = 0;
    _dy = 0;
    _file = null;

    bool usable = false;
    if (stopped && send && duration >= minimum && file != null) {
      try {
        usable = await file.length() > 0;
      } catch (_) {}
    }
    _finishing = false;
    if (!_disposed && !_discard && usable && _interrupted) {
      _draft = file;
      _emit();
      return;
    }
    _elapsed = Duration.zero;
    _peaks.clear();
    _emit();
    if (_disposed || _discard || !send || duration < minimum) {
      await _delete(file);
      if (_disposed) await _disposeRecorder();
      return;
    }
    if (!usable || file == null || onRecorded == null) {
      await _delete(file);
      onMessage?.call(
        kIsWeb
            ? 'Voice notes record on the phone app'
            : 'Could not save the voice note. Please record again.',
      );
      return;
    }
    AzamanHaptics.commit();
    onRecorded?.call(
      file,
      duration.inSeconds.clamp(1, 1 << 30),
      peaks.isEmpty ? List<int>.filled(20, 30) : peaks,
    );
  }

  Future<void> _delete(File? file) async {
    try {
      await file?.delete();
    } catch (_) {}
  }

  Future<void> _disposeRecorder() async {
    final recorder = _recorder;
    _recorder = null;
    try {
      await recorder?.dispose();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    ChatSounds.setBusy(this, false);
    onRecorded = null;
    onMessage = null;
    _tick?.cancel();
    if (active) {
      // Pending start and stop operations own the native recorder until
      // their cleanup completes. Never dispose it under an in-flight call.
      unawaited(cancel());
    } else {
      unawaited(_disposeRecorder());
    }
    super.dispose();
  }
}

/// The mic. Hold, slide, release.
class AudioRecorderButton extends ConsumerStatefulWidget {
  final OnAudioRecorded onRecorded;
  final VoidCallback? onHint;

  /// When true the button is disabled (e.g. while another upload is in
  /// progress).
  final bool disabled;

  /// The visual size of the mic button.
  final double size;

  final ValueChanged<bool>? onRecordingStateChanged;

  /// A solid accent circle with the mic in the accent's ink (the chat
  /// composer's separate mic button) instead of the soft accent tint.
  final bool solid;

  /// A controller the caller owns, so it can draw the strip itself (the chat
  /// composer puts it in the field's place). With none, the button makes its
  /// own and draws a strip beside itself.
  final VoiceRecorderController? controller;

  const AudioRecorderButton({
    super.key,
    required this.onRecorded,
    this.onHint,
    this.disabled = false,
    this.size = 36,
    this.onRecordingStateChanged,
    this.solid = false,
    this.controller,
  });

  @override
  ConsumerState<AudioRecorderButton> createState() =>
      _AudioRecorderButtonState();
}

class _AudioRecorderButtonState extends ConsumerState<AudioRecorderButton>
    with WidgetsBindingObserver {
  late VoiceRecorderController _c;
  bool _ownsController = false;
  Timer? _holdTimer;
  Offset _down = Offset.zero;
  bool _holding = false;
  bool _wasActive = false;
  int? _pointer;
  bool _sendOnLift = false;
  bool _foreground = true;

  /// How long a press must last before it is a hold, and how far it may drift
  /// before it is a scroll, not a hold.
  static const Duration _holdAfter = Duration(milliseconds: 120);
  static const double _slop = 18;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _bind();
  }

  void _clearGesture() {
    _holdTimer?.cancel();
    _holding = false;
    _pointer = null;
    _sendOnLift = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _clearGesture();
      unawaited(_c.interrupt());
    }
  }

  static const _learnedKey = 'voiceNote.holdLearned.v1';
  int _hintGeneration = 0;

  void _recorded(File file, int duration, List<int> peaks) {
    _hintGeneration++;
    widget.onRecorded(file, duration, peaks);
    unawaited(_rememberHold());
  }

  Future<void> _rememberHold() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_learnedKey) != true) {
        await prefs.setBool(_learnedKey, true);
      }
    } catch (_) {
      // A preference failure must not interfere with a voice note.
    }
  }

  Future<void> _hint() async {
    final generation = ++_hintGeneration;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_learnedKey) == true) return;
    } catch (_) {}
    if (!mounted ||
        generation != _hintGeneration ||
        widget.disabled ||
        !_foreground ||
        _c.active ||
        _pointer != null) {
      return;
    }
    final hint = widget.onHint;
    if (hint != null) {
      hint();
    } else {
      _say('Hold to record, release to send');
    }
  }

  void _bind() {
    final external = widget.controller;
    _ownsController = external == null;
    _c = external ?? VoiceRecorderController();
    _c.onRecorded = _recorded;
    _c.onMessage = _say;
    _c.addListener(_changed);
  }

  void _unbind() {
    _hintGeneration++;
    _clearGesture();
    _c.removeListener(_changed);
    if (_ownsController) {
      _c.dispose();
    } else {
      _c.onRecorded = null;
      _c.onMessage = null;
      if (_c.active) unawaited(_c.cancel());
    }
  }

  @override
  void didUpdateWidget(AudioRecorderButton old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _unbind();
      _bind();
    } else {
      _c.onRecorded = _recorded;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unbind();
    super.dispose();
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(azMessage(message));
  }

  void _changed() {
    if (!mounted) return;
    if (_c.hasDraft) _clearGesture();
    if (_c.active != _wasActive) {
      _wasActive = _c.active;
      widget.onRecordingStateChanged?.call(_wasActive);
    }
    setState(() {});
  }

  void _onDown(PointerDownEvent e) {
    if (widget.disabled || !_foreground || _pointer != null) return;
    _hintGeneration++;
    _pointer = e.pointer;
    _down = e.position;
    _holding = false;
    _sendOnLift = _c.locked && !_c._finishing;
    if (_c.active) return;
    _holdTimer?.cancel();
    _holdTimer = Timer(_holdAfter, () {
      if (widget.disabled || !_foreground || _c.active) return;
      _holding = true;
      _c.begin();
    });
  }

  void _onMove(PointerMoveEvent e) {
    if (_pointer != e.pointer) return;
    final d = e.position - _down;
    if (_sendOnLift && d.distance > _slop) _sendOnLift = false;
    if (!_holding) {
      // Drifted before the hold began: it is a scroll, not a hold.
      if (_holdTimer?.isActive == true && d.distance > _slop) {
        _holdTimer?.cancel();
      }
      return;
    }
    _c.drag(d.dx, d.dy);
  }

  void _onUp(PointerEvent e) {
    if (_pointer != e.pointer) return;
    final send = _sendOnLift;
    final wasHolding = _holding;
    final timerWasPending = _holdTimer?.isActive == true;
    _clearGesture();
    if (e is PointerCancelEvent || widget.disabled || !_foreground) {
      unawaited(_c.interrupt());
      return;
    }
    if (wasHolding) {
      _c.release();
    } else if (send && _c.locked) {
      _c.send();
    } else if (timerWasPending && !widget.disabled) {
      // A quick tap: tell the member how it works.
      HapticFeedback.selectionClick();
      unawaited(_hint());
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final motion = AzControlMotion.of(context, ref);
    final big = _c.active && !_c.locked;
    final s = widget.size;
    final shift = Offset(
      _c.dragDx.clamp(-120.0, 0.0) * 0.5,
      _c.dragDy.clamp(-80.0, 0.0) * 0.6,
    );

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        if (_ownsController && _c.active)
          Positioned(
            right: s + 12,
            bottom: 0,
            child: SizedBox(
              width: MediaQuery.sizeOf(context).width - s - 40,
              child: VoiceRecordingStrip(
                controller: _c,
                colors: colors,
                height: s,
              ),
            ),
          ),
        if (_c.recording && !_c.locked)
          Positioned(
            bottom: s + 10,
            child: _LockPill(progress: _c.lockProgress, colors: colors),
          ),
        Semantics(
          button: true,
          label: _c.locked ? 'Send voice note' : 'Hold to record a voice note',
          onTap: _c.locked && _foreground && !widget.disabled ? _c.send : null,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onDown,
            onPointerMove: _onMove,
            onPointerUp: _onUp,
            onPointerCancel: _onUp,
            child: SizedBox(
              width: s,
              height: s,
              child: OverflowBox(
                maxWidth: s * 1.6,
                maxHeight: s * 1.6,
                child: Transform.translate(
                  offset: _c.recording && !_c.locked ? shift : Offset.zero,
                  child: AnimatedContainer(
                    duration: motion.release,
                    curve: Curves.easeOutBack,
                    width: big ? s * 1.4 : s,
                    height: big ? s * 1.4 : s,
                    decoration: BoxDecoration(
                      color: _c.cancelling
                          ? colors.danger
                          : _c.locked || widget.solid
                          ? colors.accent.withValues(
                              alpha: widget.solid && widget.disabled ? 0.4 : 1,
                            )
                          : colors.accent.withValues(
                              alpha: widget.disabled ? 0.05 : 0.12,
                            ),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AnimatedSwitcher(
                      duration: motion.release,
                      transitionBuilder: (child, anim) =>
                          ScaleTransition(scale: anim, child: child),
                      child: Icon(
                        _c.locked ? HugeIconsSolid.sent : HugeIconsStroke.mic01,
                        key: ValueKey(_c.locked),
                        color: _c.cancelling
                            ? Colors.white
                            : _c.locked
                            ? colors.onAccent
                            : widget.solid
                            ? colors.onAccent
                            : colors.accent.withValues(
                                alpha: widget.disabled ? 0.4 : 1.0,
                              ),
                        size: big ? 26 : 20,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The pill above the mic that fills as the finger rises towards the lock.
class _LockPill extends StatelessWidget {
  const _LockPill({required this.progress, required this.colors});
  final double progress;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final lift = progress * 34;
    return Transform.translate(
      offset: Offset(0, -lift),
      child: Container(
        key: const ValueKey('voice-lock-pill'),
        width: 40,
        height: 64 - progress * 14,
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(
              color: Colors.black26,
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              progress > 0.85
                  ? HugeIconsStroke.lockKey
                  : HugeIconsStroke.squareUnlock02,
              size: 16,
              color: colors.accent,
            ),
            const SizedBox(height: 4),
            Opacity(
              opacity: 1 - progress,
              child: Icon(
                HugeIconsStroke.arrowUp01,
                size: 18,
                color: colors.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The recording strip: pulsing dot, timer, live waveform, and either the
/// slide-to-cancel hint (holding) or a Cancel button (locked). It fills the
/// space it is given, so the composer can put it where the field was.
class VoiceRecordingStrip extends StatefulWidget {
  const VoiceRecordingStrip({
    super.key,
    required this.controller,
    required this.colors,
    this.height = 48,
  });

  final VoiceRecorderController controller;
  final AzamanColors colors;
  final double height;

  @override
  State<VoiceRecordingStrip> createState() => _VoiceRecordingStripState();
}

class _VoiceRecordingStripState extends State<VoiceRecordingStrip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.controller.hasDraft) {
      _pulse.loopInMotion(context, reverse: true, rest: 1);
    }
  }

  @override
  void didUpdateWidget(VoiceRecordingStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller.hasDraft) _pulse.stop();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  String _time(Duration d) =>
      '${d.inMinutes}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final cancelling = c.cancelling;
        final accent = cancelling ? colors.danger : colors.accent;
        return Container(
          key: const ValueKey('voice-recording-strip'),
          height: widget.height,
          padding: const EdgeInsets.only(left: 16, right: 6),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(widget.height / 2),
          ),
          child: c.hasDraft
              ? Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Unsent · ${_time(c.elapsed)}',
                          key: const ValueKey('voice-draft'),
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('voice-cancel'),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.danger,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: c.cancel,
                      child: const Text('Discard'),
                    ),
                  ],
                )
              : Row(
                  children: [
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, __) => Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: colors.danger.withValues(
                            alpha: 0.45 + _pulse.value * 0.55,
                          ),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 44,
                      child: Text(
                        _time(c.elapsed),
                        key: const ValueKey('voice-timer'),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Expanded(
                      child: _Wave(
                        peaks: c.peaks,
                        color: accent.withValues(
                          alpha: cancelling ? 0.5 : 0.85,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (c.locked)
                      GestureDetector(
                        key: const ValueKey('voice-cancel'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          c.cancel();
                        },
                        child: Container(
                          height: widget.height - 12,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.danger.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            'Cancel',
                            style: TextStyle(
                              color: colors.danger,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      )
                    else
                      // Only the hint follows the finger, and fades as it goes.
                      Transform.translate(
                        offset: Offset(c.dragDx.clamp(-90.0, 0.0) * 0.25, 0),
                        child: Opacity(
                          opacity: cancelling ? 1 : 1 - c.cancelProgress * 0.7,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  HugeIconsStroke.arrowLeft01,
                                  size: 18,
                                  color: cancelling
                                      ? colors.danger
                                      : colors.textTertiary,
                                ),
                                Text(
                                  cancelling
                                      ? 'Release to cancel'
                                      : 'Slide to cancel',
                                  style: TextStyle(
                                    color: cancelling
                                        ? colors.danger
                                        : colors.textTertiary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

/// The live waveform: the newest bars on the right, filling the width.
class _Wave extends StatelessWidget {
  const _Wave({required this.peaks, required this.color});
  final List<int> peaks;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        const bar = 3.0;
        const gap = 2.5;
        final fit = math.max(1, (box.maxWidth / (bar + gap)).floor());
        final shown = peaks.length > fit
            ? peaks.sublist(peaks.length - fit)
            : peaks;
        return ClipRect(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (final v in shown)
                Container(
                  width: bar,
                  height: (v / 100 * 26).clamp(3.0, 26.0),
                  margin: const EdgeInsets.only(left: gap),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
