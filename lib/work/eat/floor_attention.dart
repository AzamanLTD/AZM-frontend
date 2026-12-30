// lib/work/eat/floor_attention.dart
// =============================================================================
// TABLE ALERTS (Work mode, Eat): one compact line above the tab band saying
// which table wants someone, whatever tab the waiter is on.
//
//   GET /dine-in/floor/attention on assigned ticket changes and every 15 seconds
//
// It reads only while the shell is the page on screen, the app is in front and
// the shift is confirmed. A failed read, the end of duty, a change of job or
// leaving the page clears the line: an old alert is never shown as current.
// A dismissed alert stays away until the server stops sending it.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/floor/floor_widgets.dart';
import 'package:azaman/screens/worker/floor/waiter_table_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_message.dart';

const Duration kFloorAttentionEvery = Duration(seconds: 15);

/// Shorter than the interval, so two reads never overlap.
const Duration _readLimit = Duration(seconds: 10);

// ── Sound ────────────────────────────────────────────────────────────────────

/// Off until the waiter turns it on; kept on this phone.
class FloorAlertSound extends StateNotifier<bool> {
  FloorAlertSound() : super(false) {
    unawaited(_load());
  }

  static const prefsKey = 'work_floor_alert_sound';
  bool _picked = false;

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getBool(prefsKey);
      if (mounted && !_picked) state = saved ?? false;
    } catch (_) {
      // Unreadable settings leave the sound off.
    }
  }

  Future<void> set(bool on) async {
    _picked = true;
    state = on;
    try {
      await (await SharedPreferences.getInstance()).setBool(prefsKey, on);
    } catch (_) {
      // The choice still holds until the app closes.
    }
  }
}

final floorAlertSoundProvider = StateNotifierProvider<FloorAlertSound, bool>(
  (ref) => FloorAlertSound(),
);

/// Plays the table chime once. A phone that cannot play it stays silent.
final floorAlertChimeProvider = Provider<Future<void> Function()>((ref) {
  AudioPlayer? player;
  ref.onDispose(() => unawaited(player?.dispose()));
  return () async {
    try {
      final p = player ??= AudioPlayer();
      await p.play(
        BytesSource(floorChimeWav(), mimeType: 'audio/wav'),
        // Follows the ringer and leaves music playing. On iOS this setting is
        // shared by the whole app, so voice notes would change with it.
        ctx: defaultTargetPlatform == TargetPlatform.android
            ? AudioContextConfig(
                respectSilence: true,
                focus: AudioContextConfigFocus.mixWithOthers,
              ).build()
            : null,
      );
    } catch (_) {
      // The line on screen is the alert; the sound only helps.
    }
  };
});

/// Three short bell notes, used for nothing else in the app. Made here so no
/// audio file is needed: 16-bit mono WAV.
@visibleForTesting
Uint8List floorChimeWav() {
  const rate = 22050;
  // Match the portal's G4, D5, B4 floor signal.
  const notes = [392.0, 587.33, 493.88];
  const step = rate * 15 ~/ 100;
  const total = rate * 64 ~/ 100;
  final data = ByteData(44 + total * 2);
  void tag(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 36 + total * 2, Endian.little);
  tag(8, 'WAVEfmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, total * 2, Endian.little);
  for (var i = 0; i < total; i++) {
    var v = 0.0;
    for (var n = 0; n < notes.length; n++) {
      final t = (i - n * step) / rate;
      if (t < 0) continue;
      final attack = math.min(1.0, t / 0.005);
      v += math.sin(2 * math.pi * notes[n] * t) * attack * math.exp(-t * 11);
    }
    final fade = math.min(1.0, (total - i) / (rate * 0.03));
    data.setInt16(
      44 + i * 2,
      (v * fade * 0.38 * 32767).round().clamp(-32768, 32767),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}

// ── The line ─────────────────────────────────────────────────────────────────

class FloorAttentionBar extends ConsumerStatefulWidget {
  const FloorAttentionBar({
    super.key,
    required this.workplaceId,
    required this.active,
    required this.tone,
    this.gutter = 16,
    this.clock,
  });

  final String workplaceId;

  /// On a confirmed shift at [workplaceId], with the right to wait tables.
  final bool active;
  final WorkTone tone;
  final double gutter;
  final DateTime Function()? clock;

  @override
  ConsumerState<FloorAttentionBar> createState() => _FloorAttentionBarState();
}

typedef _AlertKey = (String, FloorAlertKind, String?, DateTime?);

class _FloorAttentionBarState extends ConsumerState<FloorAttentionBar>
    with WidgetsBindingObserver {
  Timer? _timer;
  Timer? _liveTimer;
  late final SocketService _socket;
  bool _reading = false;
  bool _changed = false;
  String? _job;

  /// Raised whenever reading stops, so a late answer is dropped.
  int _run = 0;
  bool _foreground = true;
  bool _onTop = true;
  List<FloorAlert> _alerts = const [];
  final _dismissed = <_AlertKey>{};
  final _heard = <_AlertKey>{};

  static _AlertKey _keyOf(FloorAlert a) =>
      (a.tabId, a.kind, a.ticketId, a.readyBy);

  @override
  void initState() {
    super.initState();
    _socket = ref.read(socketServiceProvider)..onFloorEvent(_onEvent);
    final app = WidgetsBinding.instance;
    app.addObserver(this);
    _foreground =
        app.lifecycleState == null ||
        app.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onTop = ModalRoute.of(context)?.isCurrent ?? true;
    _sync();
  }

  @override
  void didUpdateWidget(FloorAttentionBar old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() {
      _foreground = state == AppLifecycleState.resumed;
      _sync();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _socket.removeFloorEventListener(_onEvent);
    _liveTimer?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  void _sync() {
    final job = widget.active ? widget.workplaceId : null;
    if (job != _job) {
      _stop();
      _job = job;
      _dismissed.clear();
      _heard.clear();
    }
    final run = job != null && _foreground && _onTop;
    if (!run) {
      _stop();
    } else if (_timer == null) {
      _timer = Timer.periodic(kFloorAttentionEvery, (_) => _read());
      unawaited(_read());
    }
  }

  // The personal socket only invalidates. Shift, table, outlet and the
  // current estimate always come from a fresh authorized floor response.
  void _onEvent(String event, Map<String, dynamic> payload) {
    if (_timer == null || payload['businessProfileId'] != _job) return;
    if (event != 'waiter_estimate_changed' &&
        event != 'waiter_pass_ready' &&
        event != 'waiter_confirm_needed') {
      return;
    }
    _changed = true;
    if (!_reading) _scheduleRead();
  }

  void _scheduleRead() {
    _liveTimer ??= Timer(const Duration(milliseconds: 200), () {
      _liveTimer = null;
      unawaited(_read());
    });
  }

  void _stop() {
    _liveTimer?.cancel();
    _liveTimer = null;
    _changed = false;
    _reading = false;
    _timer?.cancel();
    _timer = null;
    _run++;
    _alerts = const [];
  }

  Future<void> _read() async {
    if (_reading || _timer == null || _liveTimer != null) return;
    _reading = true;
    _changed = false;
    final run = _run;
    FloorAttention? answer;
    try {
      answer = await FloorService(
        ref.read(apiClientProvider),
        workplaceId: _job,
      ).attention().timeout(_readLimit);
    } catch (_) {
      answer = null;
    }
    if (!mounted || run != _run) return;
    _reading = false;
    if (_changed) _scheduleRead();
    if (answer == null || !answer.onDuty) {
      if (answer != null) {
        _dismissed.clear();
        _heard.clear();
      }
      setState(() => _alerts = const []);
      return;
    }
    // The pending read predates a kitchen change. Avoid ringing for the
    // old ETA or bringing back a dismissed alert before rereading.
    if (_changed) return;
    final alerts = answer.alerts;
    final keys = alerts.map(_keyOf).toSet();
    final isNew = keys.any((k) => !_heard.contains(k));
    _heard
      ..clear()
      ..addAll(keys);
    _dismissed.retainAll(keys);
    // The waiter's own tables first, otherwise in the server's order.
    setState(
      () => _alerts = [
        ...alerts.where((a) => a.mine && a.kind != FloorAlertKind.estimate),
        ...alerts.where((a) => !a.mine),
        ...alerts.where((a) => a.kind == FloorAlertKind.estimate),
      ],
    );
    if (isNew && ref.read(floorAlertSoundProvider)) _chime();
  }

  void _chime() {
    if (AzSensory.soundEnabled) unawaited(ref.read(floorAlertChimeProvider)());
  }

  void _toggleSound(bool on) {
    unawaited(ref.read(floorAlertSoundProvider.notifier).set(on));
    if (!on) return;
    if (AzSensory.soundEnabled) {
      _chime();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage('Sounds are off for the whole app in Settings.'),
      );
    }
  }

  void _open(FloorAlert a) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WaiterTableScreen(tabId: a.tabId, clock: widget.clock),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = _alerts
        .where((a) => !_dismissed.contains(_keyOf(a)))
        .toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    final colors = ref.watch(themeProvider).colors;
    final sound = ref.watch(floorAlertSoundProvider);
    // Service calls still come first. Among estimates show the oldest missed
    // time or the next deadline, keeping server order for equal times.
    final a = shown.first.kind == FloorAlertKind.estimate
        ? shown.reduce((a, b) => b.readyBy!.isBefore(a.readyBy!) ? b : a)
        : shown.first;
    final now = (widget.clock ?? DateTime.now)();
    final passed =
        a.kind == FloorAlertKind.estimate && !a.readyBy!.isAfter(now);
    final name = a.tableName?.trim() ?? '';
    final (what, icon) = switch (a.kind) {
      FloorAlertKind.arrival => (
        'Guests have arrived',
        HugeIconsStroke.userGroup,
      ),
      FloorAlertKind.bill => ('Bill requested', HugeIconsStroke.invoice01),
      FloorAlertKind.ready => ('Ready to serve', HugeIconsStroke.dish01),
      FloorAlertKind.estimate => (
        floorEstimateLabel(context, a.readyBy!, now),
        HugeIconsStroke.clock01,
      ),
      FloorAlertKind.order => (
        'Order to confirm',
        HugeIconsStroke.notification01,
      ),
    };
    final detail = [
      if (a.kind == FloorAlertKind.estimate)
        a.ticketNumber == null ? '#—' : '#${a.ticketNumber}',
      if (a.mine) 'Your table',
      if (a.dishSummary case final dishes?) dishes,
      if (shown.length > 1) '${shown.length - 1} more',
    ].join(' · ');

    return Container(
      color: colors.background,
      padding: EdgeInsets.fromLTRB(widget.gutter, 6, widget.gutter, 0),
      child: Material(
        color: colors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: widget.tone.seed),
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                liveRegion: true,
                child: InkWell(
                  key: const ValueKey('floor-alert-open'),
                  onTap: () => _open(a),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                      child: Row(
                        children: [
                          Icon(
                            icon,
                            size: 22,
                            color: passed ? colors.warning : colors.textPrimary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${name.isEmpty ? 'A table' : name} · $what',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (detail.isNotEmpty)
                                  Text(
                                    detail,
                                    maxLines: a.dishSummary == null ? 1 : 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 12,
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
              ),
            ),
            IconButton(
              key: const ValueKey('floor-alert-sound'),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: sound ? 'Turn table sound off' : 'Turn table sound on',
              onPressed: () => _toggleSound(!sound),
              icon: Icon(
                sound
                    ? HugeIconsStroke.volumeHigh
                    : HugeIconsStroke.volumeMute01,
                size: 20,
                color: colors.textSecondary,
              ),
            ),
            IconButton(
              key: const ValueKey('floor-alert-dismiss'),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: 'Dismiss',
              onPressed: () => setState(() => _dismissed.add(_keyOf(a))),
              icon: Icon(
                HugeIconsStroke.cancel01,
                size: 20,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
