// =============================================================================
// DELETE ACCOUNT
//
// Starts, shows and cancels the server's deletion process
// (services/account_deletion_service.dart). The page says only what the server
// has stored:
//   * switched off, or an older server: that, and the support address;
//   * something in the way (money, an open order): the list, in its words;
//   * nothing in the way: what goes, what stays, proof of who is asking, then
//     the request;
//   * a request already made: its date, what holds it back, and cancelling.
// While the server only records requests no date is shown, because no account
// is deleted yet.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:azaman/widgets/load_failed_state.dart';
import 'package:azaman/widgets/security/second_factor.dart';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

String _day(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

class AccountDeactivationScreen extends ConsumerStatefulWidget {
  const AccountDeactivationScreen({super.key, this.ssoGateway});

  /// Confirms an account that signs in with Google or Apple; tests replace it.
  final SsoGateway? ssoGateway;

  @override
  ConsumerState<AccountDeactivationScreen> createState() =>
      _AccountDeactivationScreenState();
}

class _AccountDeactivationScreenState
    extends ConsumerState<AccountDeactivationScreen> {
  DeletionStatus? _status;
  String? _loadProblem;

  /// Why the last action did not go through, shown beside the button.
  String? _problem;
  bool _busy = false;
  bool _agreesToForfeit = false;
  bool _agreedAgain = false;
  DeletionReason? _reason;

  AccountDeletionService get _service =>
      ref.read(accountDeletionServiceProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loadProblem != null) setState(() => _loadProblem = null);
    try {
      final status = await _service.status();
      if (mounted) setState(() => _status = status);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = null;
        _loadProblem = plainError(e);
      });
    }
  }

  /// Runs one action, then reads the stored state again, whatever happened: a
  /// lost answer may hide a request that did go through.
  Future<void> _run(Future<bool> Function() action, {String? done}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    var confirmed = false;
    var attempted = true;
    try {
      attempted = confirmed = await action();
    } on SsoCancelledException {
      attempted = false;
    } on SsoNotConfiguredException catch (e) {
      problem = e.reason;
    } on SsoException catch (e) {
      problem = e.message;
    } on ApiException catch (e) {
      // The page itself shows these two once it is read again.
      const shown = {'DELETION_BLOCKED', 'ALREADY_REQUESTED'};
      problem =
          shown.contains(e.code) || AccountDeletionService.isUnavailable(e)
          ? null
          : plainError(e);
    } catch (e) {
      problem = plainError(e);
    }
    if (!mounted) return;
    if (attempted) await _load();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
    if (confirmed && done != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(done), behavior: SnackBarBehavior.floating),
      );
    }
  }

  Future<void> _ask() async {
    final status = _status!;
    if (!await _confirm(status) || !mounted) return;
    await _run(() => _prove(status));
  }

  Future<void> _cancel() => _run(() async {
    await _service.cancel();
    return true;
  }, done: 'Your account deletion was cancelled.');

  Future<void> _agreeAgain() => _run(() async {
    await _service.acknowledgeForfeit();
    return _agreedAgain = true;
  });

  /// Collects the proof the server asks for and sends the request. False when
  /// the person closed a prompt: nothing was sent, or it was refused.
  Future<bool> _prove(DeletionStatus status) async {
    final methods = await _service.signInMethods();
    if (!mounted) return false;

    String? password;
    ({String provider, String idToken})? proof;
    if (methods.hasPassword) {
      password = await _factor(SecondFactorKind.password);
      if (password == null) return false;
    } else {
      proof = await _providerProof(methods);
      if (proof == null) return false;
    }

    var code = '';
    for (var i = 0; i < SecondFactorGate.maxPrompts; i++) {
      final SecondFactorKind next;
      final String? why;
      try {
        await _service.request(
          reason: _reason,
          acknowledgeForfeit: status.forfeits != null && _agreesToForfeit,
          password: password,
          providerProof: proof,
          code: code,
        );
        return true;
      } on ApiException catch (e) {
        if (e.code == 'PASSWORD_INVALID') {
          (next, why) = (
            SecondFactorKind.password,
            'That password did not match. Try again.',
          );
        } else if (e.code == SecondFactorCodes.authenticatorRequired) {
          (next, why) = (SecondFactorKind.authenticator, null);
        } else if (e.code == SecondFactorCodes.totpReplayed) {
          (next, why) = (
            SecondFactorKind.authenticator,
            'That code was already used. Wait for the next one.',
          );
        } else if (e.statusCode == 401 && e.code == null && code.isNotEmpty) {
          (next, why) = (
            SecondFactorKind.authenticator,
            'That code did not work. Enter the current one.',
          );
        } else {
          rethrow;
        }
      }
      if (!mounted) return false;
      final answer = await _factor(next, why: why);
      if (answer == null) return false;
      if (next == SecondFactorKind.password) {
        password = answer;
      } else {
        code = answer;
      }
    }
    throw const SecondFactorNotVerified(
      'That could not be confirmed, so nothing was asked for.',
    );
  }

  Future<String?> _factor(SecondFactorKind kind, {String? why}) async =>
      (await showSecondFactorSheet(
        context,
        kind: kind,
        title: 'Confirm it is you',
        actionLabel: 'Ask for deletion',
        errorText: why,
      ))?.value;

  /// A fresh Google or Apple sign-in, for an account without a password.
  Future<({String provider, String idToken})?> _providerProof(
    SignInMethods methods,
  ) async {
    final provider = methods.google && methods.apple
        ? await _pickProvider()
        : methods.apple
        ? SsoProvider.apple
        : SsoProvider.google;
    if (provider == null) return null;
    final gateway = widget.ssoGateway ?? FirebaseSsoGateway();
    final idToken = provider == SsoProvider.google
        ? await gateway.acquireGoogleIdToken()
        : await gateway.acquireAppleIdToken();
    return (provider: provider.wire, idToken: idToken);
  }

  Future<SsoProvider?> _pickProvider() => showDialog<SsoProvider>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Confirm it is you'),
      children: [
        SimpleDialogOption(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          onPressed: () => Navigator.pop(ctx, SsoProvider.google),
          child: const Text('Sign in with Google'),
        ),
        SimpleDialogOption(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          onPressed: () => Navigator.pop(ctx, SsoProvider.apple),
          child: const Text('Sign in with Apple'),
        ),
      ],
    ),
  );

  Future<bool> _confirm(DeletionStatus status) async {
    final colors = ref.read(themeProvider).colors;
    final days = status.graceDays;
    final when = !status.erasureActive
        ? 'We will record your request. Nothing is deleted until deletion is '
              'switched on, and we will tell you first.'
        : 'Your account will be deleted '
              '${days == null ? 'after a waiting time' : 'after $days days'}. '
              'You can cancel until then. After that it cannot be undone.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Delete your account?',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          when,
          style: TextStyle(color: colors.textSecondary, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Keep my account',
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.danger,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Continue',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _write() async {
    if (await writeToSupport() || !mounted) return;
    await Clipboard.setData(const ClipboardData(text: kSupportEmail));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('No mail app answered. The address is copied.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final status = _status;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: colors.surface,
        title: Text(
          'DELETE ACCOUNT',
          style: TextStyle(
            color: colors.danger,
            fontSize: 16,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
          ),
        ),
      ),
      body: status == null
          ? Center(
              child: _loadProblem == null
                  ? Semantics(
                      label: 'Loading',
                      child: CircularProgressIndicator(color: colors.danger),
                    )
                  : LoadFailedState(
                      title: "Couldn't check your account",
                      message: _loadProblem!,
                      onRetry: _load,
                    ),
            )
          : ListView(
              padding: navBandScrollPadding(
                context,
                base: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              ),
              children: [
                ...switch (status) {
                  DeletionStatus(:final request?) => _requested(
                    colors,
                    status,
                    request,
                  ),
                  DeletionStatus(available: false) => _unavailable(colors),
                  DeletionStatus(:final blockers) when blockers.isNotEmpty =>
                    _blocked(colors, blockers),
                  _ => _form(colors, status),
                },
                if (_problem != null) ...[
                  const SizedBox(height: 14),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _problem!,
                      key: const ValueKey('deletion-problem'),
                      style: TextStyle(color: colors.danger, fontSize: 14),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  // ── The four states ────────────────────────────────────────────────────────

  List<Widget> _unavailable(AzamanColors colors) => [
    _Card(
      colors: colors,
      icon: HugeIconsStroke.mail01,
      title: 'Not available in the app yet',
      body:
          'Accounts cannot be deleted from the app yet, so nothing has been '
          'asked for. Write to $kSupportEmail from the email on your account '
          'and ask us to delete it.',
    ),
    const SizedBox(height: 20),
    _button(colors, 'Write to support', _write, filled: false),
  ];

  List<Widget> _blocked(AzamanColors colors, List<DeletionBlocker> blockers) =>
      [
        _Card(
          colors: colors,
          icon: HugeIconsStroke.alertCircle,
          title: 'Your account cannot be deleted yet',
          body: 'Finish these first, then come back.',
        ),
        const SizedBox(height: 20),
        _Lines(colors: colors, lines: [for (final b in blockers) b.message]),
        const SizedBox(height: 20),
        _button(colors, 'Check again', () => _run(() async => true)),
      ];

  List<Widget> _requested(
    AzamanColors colors,
    DeletionStatus status,
    DeletionRequest request,
  ) {
    final asked = request.requestedAt == null
        ? 'You asked for this.'
        : 'You asked on ${_day(request.requestedAt!)}.';
    final day = request.scheduledFor;
    // Points earned since the person agreed to lose them. Only the server's last
    // try reports this, so it stands until the next one even once agreed.
    final agreement = _agreedAgain
        ? const <DeletionBlocker>[]
        : [
            for (final b in request.waitingOn)
              if (b.code.startsWith('FORFEIT_')) b,
          ];
    final waiting = [
      for (final b in [...status.blockers, ...agreement]) b.message,
    ];
    return [
      _Card(
        colors: colors,
        icon: HugeIconsStroke.clock01,
        title: !request.canCancel
            ? 'Your account is being deleted'
            : !status.erasureActive || day == null
            ? 'Your request is recorded'
            : 'Your account will be deleted on ${_day(day)}',
        body: !request.canCancel
            ? '$asked It has started and can no longer be cancelled.'
            : '$asked ${status.erasureActive ? '' : 'Nothing is deleted yet: '
                            'deletion is not switched on, and we will tell you '
                            'when it is. '}'
                  'Until you cancel, new orders, bookings and payments are '
                  'paused.',
      ),
      if (request.canCancel) ...[
        if (waiting.isNotEmpty) ...[
          _heading(colors, 'WHAT IT IS WAITING FOR'),
          _Lines(colors: colors, lines: waiting),
        ],
        if (agreement.isNotEmpty && status.forfeits != null) ...[
          const SizedBox(height: 14),
          _button(
            colors,
            'Agree to lose ${status.forfeits!.words}',
            _agreeAgain,
            filled: false,
          ),
        ],
        const SizedBox(height: 24),
        _button(colors, 'Cancel the deletion', _cancel),
      ],
    ];
  }

  List<Widget> _form(AzamanColors colors, DeletionStatus status) {
    final forfeits = status.forfeits;
    final days = status.graceDays;
    return [
      _Card(
        colors: colors,
        icon: HugeIconsStroke.userRemove01,
        title: status.erasureActive
            ? 'Deleted ${days == null ? 'after a waiting time' : 'after $days days'}'
            : 'Deletion is not switched on yet',
        body: status.erasureActive
            ? 'You can cancel on this page until then. New orders, bookings '
                  'and payments are paused while you wait.'
            : 'You can ask now. We record it, nothing is deleted until '
                  'deletion is switched on, and we will tell you first. New '
                  'orders, bookings and payments are paused until you cancel.',
      ),
      _heading(colors, 'WHAT IS DELETED'),
      _Lines(
        colors: colors,
        lines: const [
          'Your name, picture, email, phone number and identity documents',
          'The words and files in messages you sent, and your stories',
          'Your contacts, saved addresses and saved payment details',
          'Your sign-in on every phone',
        ],
      ),
      _heading(colors, 'WHAT STAYS'),
      _Lines(
        colors: colors,
        lines: const [
          'Records of orders, bookings and payments, as the law requires, '
              'without your name or contact details',
          'A business you own is paused, and its records stay',
        ],
      ),
      _heading(colors, 'WHY ARE YOU LEAVING? (OPTIONAL)'),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final r in DeletionReason.values)
            ChoiceChip(
              label: Text(r.label),
              selected: _reason == r,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              backgroundColor: colors.card,
              selectedColor: colors.danger.withValues(alpha: 0.16),
              labelStyle: TextStyle(color: colors.textPrimary, fontSize: 13),
              side: BorderSide(
                color: _reason == r ? colors.danger : colors.divider,
              ),
              onSelected: _busy
                  ? null
                  : (on) => setState(() => _reason = on ? r : null),
            ),
        ],
      ),
      if (forfeits != null) ...[
        const SizedBox(height: 20),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          activeColor: colors.danger,
          value: _agreesToForfeit,
          onChanged: _busy
              ? null
              : (v) => setState(() => _agreesToForfeit = v == true),
          title: Text(
            'I will lose ${forfeits.words}. They cannot be paid out.',
            style: TextStyle(color: colors.textPrimary, fontSize: 14),
          ),
        ),
      ],
      const SizedBox(height: 28),
      _button(
        colors,
        'Delete my account',
        forfeits != null && !_agreesToForfeit ? null : _ask,
      ),
    ];
  }

  Widget _heading(AzamanColors colors, String text) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 10),
    child: Text(
      text,
      style: TextStyle(
        color: colors.textTertiary,
        fontSize: 11,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _button(
    AzamanColors colors,
    String label,
    VoidCallback? onPressed, {
    bool filled = true,
  }) => ElevatedButton(
    style: ElevatedButton.styleFrom(
      backgroundColor: filled ? colors.danger : colors.card,
      foregroundColor: filled ? Colors.white : colors.textPrimary,
      elevation: 0,
      minimumSize: const Size.fromHeight(52),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    onPressed: _busy ? null : onPressed,
    child: _busy && filled
        ? Semantics(
            label: 'Working',
            child: const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        : Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
  );
}

class _Card extends StatelessWidget {
  const _Card({
    required this.colors,
    required this.icon,
    required this.title,
    required this.body,
  });

  final AzamanColors colors;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: colors.danger.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: colors.danger.withValues(alpha: 0.2)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: colors.danger, size: 24),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                body,
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Lines extends StatelessWidget {
  const _Lines({required this.colors, required this.lines});

  final AzamanColors colors;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    decoration: BoxDecoration(
      color: colors.card,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, line) in lines.indexed) ...[
          if (i > 0) Divider(color: colors.divider, height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              line,
              style: TextStyle(color: colors.textPrimary, fontSize: 14),
            ),
          ),
        ],
      ],
    ),
  );
}
