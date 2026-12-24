import 'package:azaman/assistant/assistant_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/kyc/kyc_repository.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/az_leave_guard.dart';

/// Identity verification, driven only by what the server says.
///
/// Opens by asking `GET /kyc/status`. Nothing reads as verified until that
/// answer says so. Starting a check calls `POST /kyc/initialize`, opens the
/// hosted page when the server returns one, then asks the status again.
///
/// The screen holds no animation of its own (progress indicators are the
/// platform's), so its Full, Lite and Still behaviours are the same: still.
class KycVerificationScreen extends ConsumerStatefulWidget {
  const KycVerificationScreen({super.key});

  @override
  ConsumerState<KycVerificationScreen> createState() =>
      _KycVerificationScreenState();
}

enum _Load { loading, failed, ready }

class _KycVerificationScreenState extends ConsumerState<KycVerificationScreen> with HideAssistant<KycVerificationScreen> {
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _idNumber = TextEditingController();
  final _dob = TextEditingController();

  KycIdType _idType = KycIdType.passport;

  _Load _load = _Load.loading;
  bool _offline = false;
  String? _loadMessage;
  KycStatusInfo? _info;

  bool _starting = false;
  String? _formError;
  String? _widgetUrl;
  bool _showForm = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _idNumber.dispose();
    _dob.dispose();
    super.dispose();
  }

  /// The details form is on screen: typed answers can still be lost.
  bool get _formIsOpen {
    final phase = _info?.phase;
    return _load == _Load.ready &&
        (phase == KycPhase.unverified || phase == KycPhase.rejected);
  }

  Future<void> _refresh() async {
    setState(() {
      _load = _Load.loading;
      _loadMessage = null;
    });
    try {
      final info = await ref.read(kycRepositoryProvider).status();
      if (!mounted) return;
      setState(() {
        _info = info;
        _load = _Load.ready;
        _offline = false;
        if (info.phase != KycPhase.unverified &&
            info.phase != KycPhase.rejected) {
          _showForm = false;
        }
      });
    } on KycOffline {
      if (!mounted) return;
      setState(() {
        _load = _Load.failed;
        _offline = true;
      });
    } on KycFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _load = _Load.failed;
        _offline = false;
        _loadMessage = e.message;
      });
    }
  }

  static final _dobPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  String? _validate() {
    if (_first.text.trim().isEmpty || _last.text.trim().isEmpty) {
      return 'Enter your first and last name as they appear on the ID.';
    }
    if (_idNumber.text.trim().isEmpty) {
      return 'Enter the ${_idType.label}.';
    }
    final dob = _dob.text.trim();
    if (!_dobPattern.hasMatch(dob) || DateTime.tryParse(dob) == null) {
      return 'Enter your date of birth as YYYY-MM-DD.';
    }
    return null;
  }

  Future<void> _start() async {
    final problem = _validate();
    if (problem != null) {
      setState(() => _formError = problem);
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _starting = true;
      _formError = null;
    });
    try {
      final start = await ref
          .read(kycRepositoryProvider)
          .initialize(
            firstName: _first.text.trim(),
            lastName: _last.text.trim(),
            idType: _idType,
            idNumber: _idNumber.text.trim(),
            dob: _dob.text.trim(),
          );
      _widgetUrl = start.widgetUrl;
      var openFailed = false;
      if (start.widgetUrl != null) {
        final uri = Uri.tryParse(start.widgetUrl!);
        openFailed = uri == null || !await ref.read(kycUrlOpenerProvider)(uri);
      }
      if (!mounted) return;
      // The answer that counts is the status route, not this response.
      await _refresh();
      if (!mounted) return;
      setState(() {
        _starting = false;
        if (openFailed) {
          _formError =
              'We could not open the verification page. Try opening it again.';
        }
      });
    } on KycOffline {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _formError =
            'No connection. Check your network and try again. Nothing was sent.';
      });
    } on KycFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _formError = e.message;
      });
    }
  }

  Future<void> _reopen() async {
    final url = _widgetUrl;
    if (url == null) return;
    final uri = Uri.tryParse(url);
    final ok = uri != null && await ref.read(kycUrlOpenerProvider)(uri);
    if (!ok && mounted) {
      setState(() => _formError = 'We could not open the verification page.');
    }
  }

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    fields: [_first, _last, _idNumber, _dob],
    sending: _starting,
    // Sent to the checker, or not on screen: nothing typed can be lost.
    finished: !_formIsOpen,
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final head = _headFor(colors);

    return Scaffold(
      backgroundColor: colors.background,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          children: [
            _UpperTone(colors: colors, head: head),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                child: _lower(colors),
              ),
            ),
          ],
        ),
      ),
    );
  }

  _Head _headFor(AzamanColors colors) {
    switch (_load) {
      case _Load.loading:
        return _Head(
          icon: HugeIconsStroke.userIdVerification,
          tint: colors.textSecondary,
          title: 'Identity check',
          body: 'Asking the server where your check stands.',
        );
      case _Load.failed:
        return _Head(
          icon: _offline
              ? HugeIconsStroke.wifiDisconnected01
              : HugeIconsStroke.alert02,
          tint: colors.warning,
          title: _offline ? 'You are offline' : 'We could not check',
          body: _offline
              ? 'We cannot tell where your check stands until you are back online.'
              : (_loadMessage ?? 'The server did not answer. Try again.'),
        );
      case _Load.ready:
        final info = _info!;
        switch (info.phase) {
          case KycPhase.verified:
            return _Head(
              icon: HugeIconsStroke.checkmarkBadge01,
              tint: colors.success,
              title: 'Verified',
              body: 'The server confirms your identity is verified.',
            );
          case KycPhase.pending:
            return _Head(
              icon: HugeIconsStroke.hourglass,
              tint: colors.warning,
              title: 'Under review',
              body:
                  'Your check has started but is not finished. Nothing is '
                  'verified until the server says so.',
            );
          case KycPhase.rejected:
            return _Head(
              icon: HugeIconsStroke.cancelCircle,
              tint: colors.danger,
              title: 'Not verified',
              body: 'The check did not pass.',
            );
          case KycPhase.unverified:
            return _Head(
              icon: HugeIconsStroke.userIdVerification,
              tint: colors.accent,
              title: 'Verify your identity',
              body:
                  'It unlocks withdrawals and higher limits. We check the ID '
                  'you give us with the national records.',
            );
        }
    }
  }

  Widget _lower(AzamanColors colors) {
    switch (_load) {
      case _Load.loading:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Center(child: CircularProgressIndicator(color: colors.accent)),
        );
      case _Load.failed:
        return Column(
          children: [
            _PrimaryButton(
              colors: colors,
              label: 'Try again',
              onPressed: _refresh,
            ),
            const SizedBox(height: 12),
            _SecondaryButton(
              colors: colors,
              label: 'Back',
              onPressed: () => Navigator.maybePop(context),
            ),
          ],
        );
      case _Load.ready:
        final info = _info!;
        switch (info.phase) {
          case KycPhase.verified:
            return Column(
              children: [
                _facts(colors, info),
                const SizedBox(height: 20),
                _SecondaryButton(
                  colors: colors,
                  label: 'Done',
                  onPressed: () => Navigator.maybePop(context),
                ),
              ],
            );
          case KycPhase.pending:
            return Column(
              children: [
                _facts(colors, info),
                if (_formError != null) _ErrorLine(colors, _formError!),
                const SizedBox(height: 20),
                if (_widgetUrl != null) ...[
                  _PrimaryButton(
                    colors: colors,
                    label: 'Open the verification page',
                    onPressed: _reopen,
                  ),
                  const SizedBox(height: 12),
                ],
                _SecondaryButton(
                  colors: colors,
                  label: 'Check status',
                  icon: HugeIconsStroke.refresh,
                  onPressed: _refresh,
                ),
              ],
            );
          case KycPhase.rejected:
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _FactRow(
                  colors: colors,
                  label: 'Reason from the server',
                  value: info.reason ?? '—',
                ),
                const SizedBox(height: 20),
                if (!info.canReinitialize)
                  _Note(
                    colors,
                    'The server is not accepting a new attempt right now. '
                    'Contact support if you think this is wrong.',
                  )
                else if (!_showForm)
                  _PrimaryButton(
                    colors: colors,
                    label: 'Try again',
                    onPressed: () => setState(() => _showForm = true),
                  )
                else
                  _form(colors),
                const SizedBox(height: 12),
                _SecondaryButton(
                  colors: colors,
                  label: 'Check status',
                  icon: HugeIconsStroke.refresh,
                  onPressed: _refresh,
                ),
              ],
            );
          case KycPhase.unverified:
            return info.canReinitialize
                ? _form(colors)
                : _Note(
                    colors,
                    'The server is not accepting a check right now. Try '
                    'again later.',
                  );
        }
    }
  }

  Widget _facts(AzamanColors colors, KycStatusInfo info) {
    return Column(
      children: [
        _FactRow(colors: colors, label: 'Name', value: info.legalName ?? '—'),
        _FactRow(colors: colors, label: 'ID type', value: info.idType ?? '—'),
        _FactRow(
          colors: colors,
          label: 'ID number',
          value: info.maskedIdNumber ?? '—',
        ),
      ],
    );
  }

  Widget _form(AzamanColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Field(
          colors: colors,
          label: 'First name',
          controller: _first,
          action: TextInputAction.next,
          capitalization: TextCapitalization.words,
        ),
        const SizedBox(height: 12),
        _Field(
          colors: colors,
          label: 'Last name',
          controller: _last,
          action: TextInputAction.next,
          capitalization: TextCapitalization.words,
        ),
        const SizedBox(height: 12),
        InputDecorator(
          decoration: _decoration(colors, 'ID type'),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<KycIdType>(
              key: const Key('kyc-id-type'),
              value: _idType,
              isExpanded: true,
              dropdownColor: colors.card,
              style: TextStyle(color: colors.textPrimary, fontSize: 15),
              items: [
                for (final t in KycIdType.values)
                  DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: _starting
                  ? null
                  : (v) => setState(() => _idType = v ?? _idType),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _Field(
          colors: colors,
          label: _idType.label,
          controller: _idNumber,
          action: TextInputAction.next,
          capitalization: TextCapitalization.characters,
        ),
        const SizedBox(height: 12),
        _Field(
          colors: colors,
          label: 'Date of birth (YYYY-MM-DD)',
          controller: _dob,
          keyboard: TextInputType.datetime,
          action: TextInputAction.done,
        ),
        if (_formError != null) _ErrorLine(colors, _formError!),
        const SizedBox(height: 20),
        _PrimaryButton(
          colors: colors,
          label: 'Start verification',
          busy: _starting,
          onPressed: _starting ? null : _start,
        ),
        const SizedBox(height: 12),
        Text(
          'Your details go to the server to check against national records. '
          'Your ID number is stored encrypted.',
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.textTertiary, fontSize: 12),
        ),
      ],
    );
  }

  InputDecoration _decoration(AzamanColors colors, String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: colors.textTertiary),
      filled: true,
      fillColor: colors.card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: colors.accent.withValues(alpha: 0.5)),
      ),
    );
  }
}

class _Head {
  const _Head({
    required this.icon,
    required this.tint,
    required this.title,
    required this.body,
  });
  final IconData icon;
  final Color tint;
  final String title;
  final String body;
}

/// The upper tone: back control, a squircle badge, the state in words.
class _UpperTone extends StatelessWidget {
  const _UpperTone({required this.colors, required this.head});
  final AzamanColors colors;
  final _Head head;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.maybePop(context),
                icon: Icon(
                  HugeIconsStroke.arrowLeft01,
                  color: colors.textPrimary,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      key: const Key('kyc-badge'),
                      width: 64,
                      height: 64,
                      decoration: ShapeDecoration(
                        color: head.tint.withValues(alpha: 0.14),
                        shape: ContinuousRectangleBorder(
                          borderRadius: BorderRadius.circular(26),
                        ),
                      ),
                      child: Icon(head.icon, color: head.tint, size: 32),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      head.title,
                      key: const Key('kyc-title'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      head.body,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                        height: 1.45,
                      ),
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

class _FactRow extends StatelessWidget {
  const _FactRow({
    required this.colors,
    required this.label,
    required this.value,
  });
  final AzamanColors colors;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(color: colors.textTertiary, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.colors,
    required this.label,
    required this.controller,
    this.keyboard,
    this.action,
    this.capitalization = TextCapitalization.none,
  });
  final AzamanColors colors;
  final String label;
  final TextEditingController controller;
  final TextInputType? keyboard;
  final TextInputAction? action;
  final TextCapitalization capitalization;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      textInputAction: action,
      textCapitalization: capitalization,
      style: TextStyle(color: colors.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: colors.textTertiary),
        filled: true,
        fillColor: colors.card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.accent.withValues(alpha: 0.5)),
        ),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.colors, this.text);
  final AzamanColors colors;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(
      text,
      key: const Key('kyc-error'),
      style: TextStyle(color: colors.danger, fontSize: 13, height: 1.4),
    ),
  );
}

class _Note extends StatelessWidget {
  const _Note(this.colors, this.text);
  final AzamanColors colors;
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(color: colors.textSecondary, fontSize: 14, height: 1.45),
  );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.colors,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });
  final AzamanColors colors;
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final on = colors.isDark ? Colors.black : Colors.white;
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: on,
          minimumSize: const Size.fromHeight(52),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        onPressed: onPressed,
        child: busy
            ? SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(color: on, strokeWidth: 2),
              )
            : Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({
    required this.colors,
    required this.label,
    required this.onPressed,
    this.icon,
  });
  final AzamanColors colors;
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.card,
          foregroundColor: colors.textPrimary,
          minimumSize: const Size.fromHeight(52),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
