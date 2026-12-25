// =============================================================================
// A COPY OF MY DATA
//
//   GET /security/data-export/file        one file with everything, whole
//   GET /security/data-export?limit=500   an older server: a shorter copy
//
// The file is the server's own bytes, kept only if it arrived whole: the last
// thing the server writes in it is "complete": true. The shorter copy is shown
// as what it is, with what it holds.
// =============================================================================

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';

/// The lists in a data copy and how many records each holds, from the server's
/// own reply; a list it did not send is left out, never shown as 0.
@visibleForTesting
List<(String, int)> dataCopyCounts(Object? data) => [
  if (data is Map)
    for (final (key, label) in const [
      ('transactions', 'Payments'),
      ('deposits', 'Savings deposits'),
      ('withdrawals', 'Withdrawals'),
      ('savingsAccounts', 'Savings goals'),
      ('savedPaymentMethods', 'Saved payment accounts'),
      ('contacts', 'Contacts'),
      ('sessions', 'Sign-ins'),
    ])
      if (data[key] is List) (label, (data[key] as List).length),
];

/// Hands the file to the phone's own sheet, which can keep or send it. True
/// when the phone could open it. Tests give their own.
final keepFileProvider = Provider<Future<bool> Function(Uint8List bytes)>(
  (ref) => (bytes) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'application/json')],
        fileNameOverrides: const ['azaman-my-data.json'],
      ),
    );
    return result.status != ShareResultStatus.unavailable;
  },
);

class DataCopyScreen extends ConsumerStatefulWidget {
  const DataCopyScreen({super.key});

  @override
  ConsumerState<DataCopyScreen> createState() => _DataCopyScreenState();
}

class _DataCopyScreenState extends ConsumerState<DataCopyScreen> {
  bool _busy = false;
  String? _problem;

  /// The whole file, once it is here.
  Uint8List? _file;

  /// The shorter copy of a server without the file.
  Object? _short;
  bool _copied = false;

  Future<void> _get() async {
    setState(() {
      _busy = true;
      _problem = null;
      _copied = false;
    });
    final api = ref.read(securityApiClientProvider);
    Uint8List? file;
    Object? short;
    String? problem;
    try {
      try {
        final res = await api.get('/security/data-export/file');
        final whole = jsonDecode(utf8.decode(res.bodyBytes));
        if (whole is! Map || whole['complete'] != true) {
          throw const FormatException('the file broke off');
        }
        file = res.bodyBytes;
      } on ApiException catch (e) {
        if (e.statusCode != 404) rethrow;
        final res = await api.get('/security/data-export?limit=500');
        final body = jsonDecode(res.body);
        short = body is Map && body['data'] is Map ? body['data'] : body;
      }
    } on ApiException catch (e) {
      problem = e.code == 'EXPORT_RUNNING'
          ? 'Your copy is already being made. Try again in a few minutes.'
          : plainError(e);
    } on FormatException {
      problem = 'The file did not arrive whole, so it was not kept. Try again.';
    } catch (e) {
      problem = plainError(e);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _file = file;
      _short = short;
      _problem = problem;
    });
    if (file != null) await _keep();
  }

  Future<void> _keep() async {
    var opened = false;
    try {
      opened = await ref.read(keepFileProvider)(_file!);
    } catch (_) {
      // Said below.
    }
    if (!mounted) return;
    setState(
      () => _problem = opened
          ? null
          : 'Your phone could not open the file. Try again.',
    );
  }

  Future<void> _copy() async {
    var copied = false;
    try {
      await Clipboard.setData(
        ClipboardData(text: const JsonEncoder.withIndent('  ').convert(_short)),
      );
      copied = true;
      AzamanHaptics.confirm();
    } catch (_) {
      // Said below.
    }
    if (!mounted) return;
    setState(() {
      _copied = copied;
      _problem = copied ? null : 'Your phone did not take the copy. Try again.';
    });
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: SettingsDestination.dataExport.title,
    scrollKey: const ValueKey('data-copy-scroll'),
    lower: (context, tone, look) {
      final counts = dataCopyCounts(_short);
      final words = TextStyle(color: look.ink, fontSize: 14.5, height: 1.45);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsCard(
            tone: tone,
            dividers: false,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _file != null
                          ? 'Your file is ready. Keep it somewhere only you '
                                'can reach: it holds everything about you.'
                          : _short != null
                          ? counts.isEmpty
                                ? 'Your copy is ready.'
                                : 'Your copy is ready. In it:'
                          : 'Azaman gathers what it holds about you and gives '
                                'it to you. Other people’s private details are '
                                'left out.',
                      style: words,
                    ),
                    for (final (label, count) in counts)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: MergeSemantics(
                          child: Row(
                            children: [
                              Expanded(child: Text(label, style: words)),
                              const SizedBox(width: 10),
                              Text(
                                '$count',
                                style: words.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    if (_file != null)
                      SettingsButton(
                        look: look,
                        solid: true,
                        icon: HugeIconsStroke.download01,
                        label: 'Save the file',
                        onTap: _keep,
                      )
                    else if (_short != null)
                      SettingsButton(
                        look: look,
                        solid: true,
                        icon: HugeIconsStroke.copy01,
                        label: _copied ? 'Copied' : 'Copy as text',
                        onTap: _copy,
                      )
                    else
                      SettingsButton(
                        key: const ValueKey('data-copy-get'),
                        look: look,
                        solid: true,
                        icon: SettingsDestination.dataExport.icon,
                        label: _busy ? 'Getting your data…' : 'Get my copy',
                        busy: _busy,
                        onTap: _get,
                      ),
                    if (_problem != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _problem!,
                            style: words.copyWith(
                              color: look.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (_copied)
            SettingsNote(
              'Paste it where you want to keep it, then copy something else so '
              'it does not stay on your clipboard.',
              look: look,
            ),
        ],
      );
    },
  );
}
