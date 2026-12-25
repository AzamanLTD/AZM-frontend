// Backup codes for the authenticator: ten codes that each sign the person in
// once when they do not have their authenticator.
//
//   GET  /security/2fa/backup-codes   { authenticatorOn, left, total }
//   POST /security/2fa/backup-codes   { token } -> the ten codes, once
//
// The codes are shown once and live only on that sheet: nothing keeps them on
// the phone. A server without the route shows nothing here.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_code_boxes.dart';
import 'package:azaman/widgets/screen_privacy.dart';

/// Whether [value] can be a sign-in code: six digits from the authenticator,
/// or a backup code (ten letters and digits, with or without its dash).
bool looksLikeSignInCode(String value) => RegExp(
  r'^([0-9]{6}|[A-Za-z0-9]{5}[- ]?[A-Za-z0-9]{5})$',
).hasMatch(value.trim());

/// The codes in an answer that carries them, or null.
List<String>? backupCodesIn(Object? body) {
  final codes = body is Map ? body['backupCodes'] : null;
  if (codes is! List || codes.isEmpty) return null;
  return [for (final code in codes) '$code'];
}

String _fileText(List<String> codes) =>
    'Azaman backup codes\n\n'
    'Each code signs you in once when you do not have your authenticator.\n'
    'Keep them somewhere only you can reach.\n\n'
    '${codes.join('\n')}\n';

/// Shows [codes] once. It closes only with its own button, so a stray tap
/// cannot lose them.
Future<void> showBackupCodes(
  BuildContext context, {
  required List<String> codes,
  required AzamanColors colors,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => PopScope(
    canPop: false,
    child: PrivateScreen(
      child: _BackupCodesDialog(codes: codes, colors: colors),
    ),
  ),
);

class _BackupCodesDialog extends StatefulWidget {
  const _BackupCodesDialog({required this.codes, required this.colors});
  final List<String> codes;
  final AzamanColors colors;

  @override
  State<_BackupCodesDialog> createState() => _BackupCodesDialogState();
}

class _BackupCodesDialogState extends State<_BackupCodesDialog> {
  /// What happened to Copy or Save, said on the sheet itself.
  String? _note;

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.codes.join('\n')));
      if (mounted) setState(() => _note = 'Copied.');
    } catch (_) {
      if (mounted) setState(() => _note = 'Could not copy. Write them down.');
    }
  }

  Future<void> _save() async {
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              utf8.encode(_fileText(widget.codes)),
              mimeType: 'text/plain',
            ),
          ],
          fileNameOverrides: const ['azaman-backup-codes.txt'],
        ),
      );
      if (mounted && result.status == ShareResultStatus.unavailable) {
        setState(() => _note = 'Could not save. Copy them or write them down.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _note = 'Could not save. Copy them or write them down.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final button = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: colors.textPrimary,
    );
    return AlertDialog(
      key: const ValueKey('backup-codes-once'),
      scrollable: true,
      backgroundColor: colors.surface,
      title: Text(
        'Your backup codes',
        style: TextStyle(color: colors.textPrimary),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Keep these somewhere safe. Each one signs you in once when you do '
            'not have your authenticator. They are not shown again.',
            style: TextStyle(color: colors.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(
              color: colors.card,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 18,
              runSpacing: 8,
              children: [
                for (final code in widget.codes)
                  Text(
                    code,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
          if (_note != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _note!,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton.icon(
          onPressed: _copy,
          style: button,
          icon: const Icon(HugeIconsStroke.copy01, size: 18),
          label: const Text('Copy'),
        ),
        TextButton.icon(
          onPressed: _save,
          style: button,
          icon: const Icon(HugeIconsStroke.download01, size: 18),
          label: const Text('Save'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: button,
          child: const Text('I have kept them'),
        ),
      ],
    );
  }
}

/// How many codes are left and a way to make new ones, for an authenticator
/// that is on.
class BackupCodesRow extends StatefulWidget {
  const BackupCodesRow({super.key, required this.api, required this.colors});
  final ApiClient api;
  final AzamanColors colors;

  @override
  State<BackupCodesRow> createState() => _BackupCodesRowState();
}

enum _Phase { loading, known, failed, notOffered }

class _BackupCodesRowState extends State<BackupCodesRow> {
  static const _few = 3;

  /// Owned here, not by the dialog, so it outlives the dialog's exit.
  final _token = TextEditingController();
  _Phase _phase = _Phase.loading;
  int _left = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    var phase = _Phase.failed;
    var left = 0;
    try {
      final res = await widget.api.get('/security/2fa/backup-codes');
      final body = jsonDecode(res.body);
      if (body is Map && body['left'] is int) {
        left = body['left'] as int;
        phase = _Phase.known;
      }
    } on ApiException catch (e) {
      if (e.statusCode == 404) phase = _Phase.notOffered;
    } catch (_) {
      // Said on the row, never shown as none.
    }
    if (mounted) {
      setState(() {
        _phase = phase;
        _left = left;
      });
    }
  }

  Future<void> _make() async {
    _token.clear();
    final colors = widget.colors;
    final token = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text(
          _left == 0 ? 'Make backup codes' : 'Make new backup codes?',
          style: TextStyle(color: colors.textPrimary),
        ),
        // A dialog sizes its content by intrinsic width, which the boxes' own
        // layout cannot answer, so the width is given here.
        content: SizedBox(
          width: 280,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Enter the code from your authenticator app.'
                  '${_left == 0 ? '' : ' Your old backup codes stop working.'}',
                  style: TextStyle(color: colors.textSecondary, height: 1.4),
                ),
                const SizedBox(height: 16),
                AzCodeBoxes(
                  controller: _token,
                  length: 6,
                  autofocus: true,
                  obscure: false,
                  oneTimeCode: true,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _token.text.trim()),
            child: const Text('Make codes'),
          ),
        ],
      ),
    );
    if (token == null || !mounted) return;
    if (token.length != 6) {
      setState(() => _error = 'Enter the 6-digit code from your authenticator');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    List<String>? codes;
    try {
      final res = await widget.api.post('/security/2fa/backup-codes', {
        'token': token,
      });
      codes = backupCodesIn(jsonDecode(res.body));
      if (codes == null) _error = 'The codes did not arrive. Make them again.';
    } catch (e) {
      _error = plainError(e);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (codes != null) {
      await showBackupCodes(context, codes: codes, colors: colors);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    if (_phase == _Phase.notOffered) return const SizedBox.shrink();
    final words = switch (_phase) {
      _Phase.loading => 'Checking your backup codes',
      _Phase.failed => 'Your backup codes could not be loaded just now.',
      _ when _left == 0 =>
        'You have no backup codes. Without them, losing your authenticator '
            'can lock you out.',
      _ =>
        '$_left ${_left == 1 ? 'code' : 'codes'} left. Each one signs you in '
            'once without your authenticator.'
            '${_left <= _few ? ' Make new ones soon.' : ''}',
    };
    return Padding(
      key: const ValueKey('backup-codes-row'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(color: colors.divider, height: 1),
          const SizedBox(height: 14),
          Text(
            'Backup codes',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            words,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: colors.danger, fontSize: 12.5),
                ),
              ),
            ),
          if (_phase != _Phase.loading)
            TextButton(
              onPressed: _busy
                  ? null
                  : _phase == _Phase.failed
                  ? () {
                      setState(() => _phase = _Phase.loading);
                      _load();
                    }
                  : _make,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: EdgeInsets.zero,
                foregroundColor: colors.accent,
              ),
              child: Text(
                _phase == _Phase.failed
                    ? 'Try again'
                    : _left == 0
                    ? 'Make backup codes'
                    : 'Make new ones',
              ),
            ),
        ],
      ),
    );
  }
}
