import 'dart:async';

import 'package:azaman/config.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:azaman/utils/amount_input.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';
import 'package:azaman/widgets/odometer_number.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/theme/nav_band_clearance.dart';
import 'fuel_request_api.dart';

const _grades = {
  'PETROL': 'Petrol',
  'DIESEL': 'Diesel',
  'PREMIUM': 'Premium',
  'LPG': 'LPG',
};

/// A request is an amount sent to a real station. It never reserves a pump,
/// initiates payment or infers volume from a posted price.
class DriverFuelPage extends ConsumerStatefulWidget {
  const DriverFuelPage({
    super.key,
    required this.businessId,
    this.bizId,
    required BusinessLocation this.station,
    required this.title,
    required this.isTesting,
  }) : initialRequest = null,
       onClosed = null;

  /// A notification opens only the current member's server-confirmed request.
  /// It does not authorize composing another order from notification data.
  DriverFuelPage.status({
    super.key,
    required FuelRequest request,
    required VoidCallback this.onClosed,
  }) : initialRequest = request,
       businessId = request.businessProfileId,
       station = null,
       bizId = null,
       title = 'Current request',
       isTesting = false;

  final FuelRequest? initialRequest;
  final VoidCallback? onClosed;
  final String businessId, title;
  final String? bizId;
  final BusinessLocation? station;
  final bool isTesting;

  @override
  ConsumerState<DriverFuelPage> createState() => _DriverFuelPageState();
}

class _DriverFuelPageState extends ConsumerState<DriverFuelPage>
    with WidgetsBindingObserver {
  late final FuelRequestApi _api;
  String? _grade;
  String _raw = '';
  FuelRequest? _request;
  String? _problem;
  Timer? _timer;
  bool _busy = false, _checking = false, _away = false, _expiredSession = false;
  bool _verify = false;
  bool _resumeCheck = false;
  int _visit = 0;

  bool _current(int visit) => _active && !_away && _visit == visit;

  bool get _live => !AppConfig.demoMode && _api.userId != null;
  bool get _active => mounted && !_expiredSession;
  final _latestBoard = <String, FuelLine>{};
  final _refusedGrades = <String>{};
  bool _closed = false;
  bool _retryBoard = false;

  String? get _publicId => widget.bizId ?? widget.station?.bizId;
  bool get _sameBranch {
    final station = widget.station;
    return station != null &&
        station.isActive &&
        (station.businessProfileId.isEmpty ||
            station.businessProfileId == widget.businessId) &&
        (station.bizId == null || station.bizId == _publicId);
  }

  Iterable<FuelLine> get _board => {
    for (final line in widget.station?.fuel ?? const <FuelLine>[])
      line.grade: line,
    ..._latestBoard,
  }.values;
  bool _soldOut(String id) =>
      _refusedGrades.contains(id) ||
      _board.any(
        (line) =>
            line.grade == id &&
            line.stateAt(DateTime.now()) == FuelState.finished,
      );
  bool _available(String id) => _sameBranch && !_closed && !_soldOut(id);

  @override
  void didUpdateWidget(DriverFuelPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.businessId == oldWidget.businessId &&
        widget.station?.id == oldWidget.station?.id &&
        widget.bizId == oldWidget.bizId) {
      return;
    }
    _timer?.cancel();
    _visit++;
    _request = null;
    _grade = _problem = null;
    _raw = '';
    _refusedGrades.clear();
    _latestBoard.clear();
    _closed = _retryBoard = _checking = false;
    _resumeCheck = _verify = _live;
    if (_live && !_away && !_busy) unawaited(_sync());
  }

  Future<void> _refreshBoard(int visit) async {
    final bizId = _publicId;
    if (bizId == null || bizId.isEmpty || !_sameBranch || _closed) return;
    try {
      final fresh = await _api.stationBoard(
        bizId: bizId,
        businessProfileId: widget.businessId,
        locationId: widget.station!.id,
      );
      if (!_current(visit)) return;
      final now = DateTime.now();
      _retryBoard = false;
      // Neither a missing line nor a cached older report can undo a sale
      // refusal or a sold-out line. An explicit refusal requires a newer
      // availability report than the one used when the request was sent.
      final known = {for (final line in _board) line.grade: line};
      for (final line in fresh) {
        final old = known[line.grade];
        if (old != null &&
            (line.saidAt.isBefore(old.saidAt) ||
                (line.saidAt.isAtSameMomentAs(old.saidAt) &&
                    line.stateAt(now) == FuelState.available))) {
          continue;
        }
        _latestBoard[line.grade] = line;
        if (line.stateAt(now) == FuelState.available) {
          _refusedGrades.remove(line.grade);
        }
      }
      if (_grade != null && !_available(_grade!)) {
        _grade = null;
        _problem = 'The station just reported this fuel is sold out.';
      }
    } catch (error) {
      if (!_current(visit)) return;
      if (error is FuelRequestError && error.code == 'STATION_UNAVAILABLE') {
        _closed = true;
        _grade = null;
      } else {
        _retryBoard = true;
        _problem = 'Could not refresh this station. Check again.';
      }
    }
  }

  String? get _amount {
    final text = AmountInput.wireAmount(_raw);
    if (text == null) return null;
    final parts = text.split('.');
    return '${parts.first}.${(parts.length == 1 ? '' : parts.last).padRight(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _api = ref.read(fuelRequestApiProvider);
    ref.listenManual(fuelRequestApiProvider, (_, next) {
      if (!mounted || identical(_api, next)) return;
      _timer?.cancel();
      setState(() {
        _expiredSession = true;
        _request = null;
        _raw = '';
      });
    });
    final state = WidgetsBinding.instance.lifecycleState;
    if (_live && state != null && state != AppLifecycleState.resumed) {
      _away = _resumeCheck = _verify = true;
    } else if (_live && widget.initialRequest != null) {
      _request = widget.initialRequest;
      _schedule();
    } else if (_live) {
      unawaited(_sync());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed;
    if (_away == away || !_active || !_live) return;
    _timer?.cancel();
    setState(() {
      _away = away;
      if (away) {
        // The driver may have cancelled or requested fuel at a different
        // station on another phone. A previous visit can no longer speak
        // for this one, even if its network response is still pending.
        _visit++;
        _resumeCheck = _verify = true;
        _checking = false;
        _problem = null;
      }
    });
    // A create or cancel may already have reached the station. Wait for it
    // to finish before reading back the current state. Never replay a write.
    if (!away && !_busy) unawaited(_sync());
  }

  void _schedule() {
    _timer?.cancel();
    if (!_active || _away || !_live || _request?.isPending != true) return;
    _timer = Timer(Duration(seconds: _problem == null ? 5 : 12), () {
      if (!_active) return;
      if (ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_sync());
      } else {
        _schedule();
      }
    });
  }

  Future<void> _sync({bool refreshBoard = false}) async {
    if (!_active || _away || _busy || _checking || !_live) return;
    final visit = _visit;
    _timer?.cancel();
    final old = _request;
    final checkStock = refreshBoard || _resumeCheck || _retryBoard;
    if (refreshBoard) _retryBoard = true;
    setState(() {
      _checking = true;
      if (old == null) {
        _verify = true;
        _problem = null;
      }
    });
    try {
      final result = await _api.current();
      if (!_current(visit)) return;
      if (checkStock && result?.isActive != true) {
        await _refreshBoard(visit);
        if (!_current(visit)) return;
      }
      setState(() {
        if (old != null &&
            result != null &&
            old.id == result.id &&
            (!old.matches(result) || (!old.isPending && result.isPending))) {
          _verify = true;
          _problem = 'The details changed. Check with the attendant.';
          return;
        }
        _resumeCheck = false;
        _request = result?.isActive == true ? result : null;
        _verify = false;
        if (result == null && old?.isPending == true) {
          _problem =
              'This request is no longer open. Check with the attendant before sending another.';
        } else if (result?.isActive == true || !checkStock) {
          _problem = null;
        }
      });
      if (_request == null) widget.onClosed?.call();
    } catch (_) {
      if (_current(visit)) {
        setState(() {
          if (old != null &&
              old.isPending &&
              !DateTime.now().isBefore(old.expiresAt)) {
            _verify = true;
            _request = null;
            _problem =
                'Time is up. Check with the attendant before sending another request.';
          } else {
            _problem = 'Could not check the station request. Try again.';
          }
        });
      }
    } finally {
      if (_current(visit)) {
        setState(() => _checking = false);
        _schedule();
      }
    }
  }

  Future<void> _submit() async {
    if (!_live || _away || _busy || _checking || _verify || !_active) return;
    final visit = _visit;
    final before = _request;
    if (before == null && widget.station == null) return;
    final amount = _amount;
    final grade = _grade;
    if (before == null &&
        (amount == null || grade == null || !_available(grade))) {
      return;
    }
    _timer?.cancel();
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final result = before != null
          ? await _api.cancel(before)
          : await _api.create(
              locationId: widget.station!.id,
              businessProfileId: widget.businessId,
              grade: grade!,
              amountGhs: amount!,
            );
      if (!_current(visit)) return;
      setState(() {
        _request = result.isActive ? result : null;
        if (!result.isActive) {
          _problem = result.status == 'CANCELLED'
              ? 'Request cancelled.'
              : 'Request expired.';
        }
      });
      if (_request == null) widget.onClosed?.call();
    } on FuelRequestError catch (error) {
      if (!_current(visit)) return;
      setState(() {
        _verify =
            before != null ||
            error.uncertain ||
            error.code == 'SESSION_CHANGED' ||
            error.code == 'REQUEST_PENDING';
        if (before == null && error.code == 'GRADE_FINISHED' && grade != null) {
          _refusedGrades.add(grade);
          _grade = null;
        }
        if (before == null && error.code == 'STATION_UNAVAILABLE') {
          _closed = true;
          _grade = null;
        }
        _problem = switch (error.code) {
          'NO_ATTENDANT' =>
            'This station has no one available to receive requests.',
          'GRADE_FINISHED' =>
            'The station just reported this fuel is sold out.',
          'REQUEST_LIMIT' => 'Please wait before sending another request.',
          'REQUEST_PENDING' =>
            'You already have an open request. Check it before continuing.',
          _ => error.message,
        };
      });
    } catch (_) {
      if (_current(visit)) {
        setState(() {
          _verify = true;
          _problem =
              'Request not confirmed. Check its status before trying again.';
        });
      }
    } finally {
      if (_active) {
        setState(() => _busy = false);
        if (!_away && _visit != visit) {
          unawaited(_sync());
        } else {
          _schedule();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    body: AzMoneyStage(
      mood: AzMoneyMood.send,
      child: SafeArea(
        child: Builder(
          builder: (context) {
            final skin = AzStageSkin.maybeOf(context)!;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        constraints: const BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                        onPressed: () => Navigator.maybePop(context),
                        color: skin.ink,
                        icon: const Icon(HugeIconsStroke.arrowLeft01),
                      ),
                      Expanded(
                        child: Text(
                          'Request fuel',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: skin.ink,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                Expanded(
                  child: _expiredSession
                      ? const Center(
                          child: Text('Account changed. Reopen Fuel.'),
                        )
                      : _resumeCheck
                      ? Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_busy || _checking)
                                  const Text('Checking station request…')
                                else
                                  ..._feedback(),
                              ],
                            ),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, box) => SingleChildScrollView(
                            padding: EdgeInsets.only(
                              bottom: navBandClearance(context),
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight:
                                    (box.maxHeight - navBandClearance(context))
                                        .clamp(0.0, box.maxHeight),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _station(skin),
                                  if (_request case final request?)
                                    ..._status(request, skin)
                                  else if (widget.station == null)
                                    ..._feedback()
                                  else
                                    ..._compose(skin, box.maxHeight),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _station(AzStageSkin skin) {
    final request = _request;
    final other =
        request != null &&
        (request.locationId != widget.station?.id ||
            request.businessProfileId != widget.businessId);
    final label = request?.station ?? widget.station?.label ?? widget.title;
    final name = other ? 'Current request' : widget.title;
    final detail = name.trim() == label.trim()
        ? widget.station?.address ?? ''
        : label;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 14),
      child: Row(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: skin.card,
              borderRadius: BorderRadius.circular(21),
            ),
            child: Icon(HugeIconsStroke.fuelStation, size: 32, color: skin.ink),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: skin.ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    style: TextStyle(color: skin.inkMuted, fontSize: 15),
                  ),
                if (!other && widget.isTesting) const Text('Testing station'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _money(String raw, AzStageSkin skin) => Padding(
    key: const ValueKey('fuel-driver-amount'),
    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('GH₵ ', style: AzStageType.amount(skin.inkMuted, size: 30)),
          OdometerNumber(
            value: AmountInput.display(raw),
            style: AzStageType.amount(skin.ink, size: 60),
            semanticsLabel: '${AmountInput.display(raw)} cedis',
          ),
        ],
      ),
    ),
  );

  List<Widget> _compose(AzStageSkin skin, double height) {
    if (_closed || !_sameBranch) {
      return [
        const Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'This station is unavailable. Go back and choose another station.',
            textAlign: TextAlign.center,
          ),
        ),
      ];
    }
    final enabled =
        _live &&
        !_verify &&
        !_busy &&
        !_checking &&
        _amount != null &&
        _grade != null &&
        _available(_grade!);
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 2,
          children: [
            for (final grade in _grades.entries)
              Semantics(
                selected: _grade == grade.key,
                child: TextButton(
                  key: ValueKey('fuel-grade-${grade.key}'),
                  onPressed: _busy || _checking || !_available(grade.key)
                      ? null
                      : () => setState(() {
                          _grade = grade.key;
                          if (!_retryBoard &&
                              !_verify &&
                              _grades.keys.any(_soldOut)) {
                            _problem = null;
                          }
                        }),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    backgroundColor: _grade == grade.key
                        ? skin.primaryFill
                        : Colors.transparent,
                    foregroundColor: _grade == grade.key
                        ? skin.onPrimary
                        : skin.ink,
                  ),
                  child: Text(
                    _available(grade.key)
                        ? grade.value
                        : '${grade.value} · sold out',
                  ),
                ),
              ),
          ],
        ),
      ),

      Column(
        children: [
          _money(_raw, skin),
          Text(
            _grade == null ? 'Choose your fuel' : 'Pay at the station',
            textAlign: TextAlign.center,
            style: TextStyle(color: skin.inkMuted),
          ),
          const SizedBox(height: 18),
        ],
      ),

      AzStageLower(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
          child: Column(
            children: [
              AmountKeypad(
                rowHeight: height < 680 ? 48 : 56,
                onKey: (key) {
                  if (_busy) return;
                  final next = AmountInput.applyKey(_raw, key);
                  if (next.split('.').first.length <= 6) {
                    setState(() => _raw = next);
                  }
                },
              ),
              const SizedBox(height: 10),
              AzStagePrimaryButton(
                key: const ValueKey('fuel-driver-send'),
                label: _busy ? 'Sending…' : 'Send to attendant',
                enabled: enabled,
                onTap: enabled ? _submit : null,
              ),
              const SizedBox(height: 10),
              Text(
                AppConfig.demoMode
                    ? 'Preview only. No request will be sent.'
                    : !_live
                    ? 'Sign in to send a request.'
                    : 'No payment is taken in Azaman.',
                textAlign: TextAlign.center,
              ),
              ..._feedback(),
              if (_live &&
                  !_verify &&
                  _publicId?.isNotEmpty == true &&
                  (_retryBoard || _grades.keys.any(_soldOut)))
                Builder(
                  builder: (ctx) => TextButton(
                    key: const ValueKey('fuel-refresh-grades'),
                    style: _link(ctx),
                    onPressed: _busy || _checking
                        ? null
                        : () => _sync(refreshBoard: true),
                    child: const Text('Refresh fuel availability'),
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  // Read the active lower tone's foreground inside the stage, including
  // when the chosen card has a dark lower half on a light page.
  ButtonStyle _link(BuildContext context) =>
      TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ).copyWith(
        foregroundColor: WidgetStatePropertyAll(
          DefaultTextStyle.of(context).style.color,
        ),
      );

  List<Widget> _feedback() => [
    if (_problem case final message?)
      Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(message, textAlign: TextAlign.center),
        ),
      ),
    if (_verify || _request?.isPending == true)
      Builder(
        builder: (ctx) => TextButton(
          style: _link(ctx),
          onPressed: _checking || _busy ? null : _sync,
          child: Text(_checking ? 'Checking…' : 'Check status'),
        ),
      ),
  ];

  List<Widget> _status(FuelRequest r, AzStageSkin skin) {
    final pending = r.isPending;
    return [
      Column(
        children: [
          _money(r.amountGhs, skin),
          Text(
            '${_grades[r.grade]} · Pay at the station',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 18),
        ],
      ),

      AzStageLower(
        child: Builder(
          builder: (ctx) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
            child: Column(
              children: [
                const Text(
                  'Match this reference with the attendant',
                  textAlign: TextAlign.center,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      r.reference,
                      style: const TextStyle(
                        fontSize: 38,
                        letterSpacing: 5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    pending
                        ? 'Waiting for attendant'
                        : 'Attendant acknowledged',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  pending
                      ? "Open until ${DateFormat('HH:mm', 'en_US').format(r.expiresAt.toUtc())} GMT. No payment has been made."
                      : 'Pay the attendant at the station. No money moved in Azaman.',
                  textAlign: TextAlign.center,
                ),
                ..._feedback(),
                if (pending)
                  TextButton(
                    style: _link(ctx),
                    onPressed: _busy || _checking || _verify ? null : _submit,
                    child: Text(_busy ? 'Cancelling…' : 'Cancel request'),
                  )
                else ...[
                  AzStagePrimaryButton(
                    label: 'Done',
                    onTap:
                        widget.onClosed ??
                        () => Navigator.of(context).maybePop(),
                  ),
                  if (widget.station != null)
                    TextButton(
                      style: _link(ctx),
                      onPressed: () => setState(() {
                        _request = null;
                        _raw = '';
                        _grade = null;
                      }),
                      child: const Text('New request'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    ];
  }
}
