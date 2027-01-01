import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/utils/new_handle_rules.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_button.dart';

/// Nobody asked this person for a username: their account was made with Google
/// or Apple, and carries a stand-in.
bool mayChooseUsername(String? username) =>
    (username ?? '').isNotEmpty && PersonName.handle(username).isEmpty;

/// A username to begin with, from the name a person goes by: 'Ama Owusu' is
/// 'ama_owusu'. Empty when the name gives none.
String usernameFromName(String? name) {
  if (name == null || name.contains('@')) return '';
  final words = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), '')
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .take(2)
      .join('_');
  return NewHandleRules.problem(words) == null ? words : '';
}

/// The one question a username is: a field, whether what is typed is free
/// while it is typed, and a button. The server decides (PUT /users/handle).
/// Used by setup and by Settings.
class UsernameForm extends ConsumerStatefulWidget {
  const UsernameForm({
    super.key,
    required this.colors,
    required this.onDone,
    this.start = '',
    this.button = 'Use this username',
    this.autofocus = true,
  });

  /// The colours of the ground the form stands on.
  final AzamanColors colors;
  final VoidCallback onDone;

  /// What the field holds at first.
  final String start;
  final String button;
  final bool autofocus;

  @override
  ConsumerState<UsernameForm> createState() => _UsernameFormState();
}

class _UsernameFormState extends ConsumerState<UsernameForm> {
  late final _typed = TextEditingController(text: widget.start);
  Timer? _pause;
  int _revision = 0;
  bool _saving = false;
  String? _refusal;
  String? _free;
  List<String> _others = const [];

  @override
  void initState() {
    super.initState();
    if (widget.start.isNotEmpty) _askSoon();
  }

  @override
  void dispose() {
    _pause?.cancel();
    _typed.dispose();
    super.dispose();
  }

  void _changed() {
    _revision++;
    setState(() {
      _refusal = null;
      _free = null;
      _others = const [];
    });
    _askSoon();
  }

  void _askSoon() {
    _pause?.cancel();
    _pause = Timer(const Duration(milliseconds: 450), _ask);
  }

  /// Is it free? Only a help while typing: without an answer nothing is said,
  /// and the button decides.
  Future<void> _ask() async {
    final handle = NewHandleRules.normalise(_typed.text);
    if (NewHandleRules.problem(handle) != null) return;
    final revision = _revision;
    try {
      final response = await ref
          .read(apiClientProvider)
          .get('/handles/check?handle=${Uri.encodeQueryComponent(handle)}');
      final said = jsonDecode(response.body);
      // An answer for something typed before is no answer.
      if (!mounted || _saving || revision != _revision) {
        return;
      }
      if (said is! Map ||
          (said['handle'] != null && said['handle'] != handle)) {
        return;
      }
      setState(() {
        switch (said['status']) {
          case 'AVAILABLE':
            _free = handle;
          case 'TAKEN':
            _refusal = 'Somebody has that username.';
            _others = NewHandleRules.suggestions(said['suggestions']);
          case 'INVALID':
            _refusal = (said['message'] ?? 'That username is not available.')
                .toString();
        }
      });
    } catch (_) {
      // Nothing to say.
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    _pause?.cancel();
    _revision++;
    final handle = NewHandleRules.normalise(_typed.text);
    final problem = NewHandleRules.problem(handle);
    if (problem != null) {
      setState(() => _refusal = problem);
      return;
    }
    setState(() {
      _saving = true;
      _refusal = null;
      _others = const [];
    });
    try {
      final response = await ref.read(apiClientProvider).put('/users/handle', {
        'handle': handle,
      });
      final said = jsonDecode(response.body);
      if (said is! Map ||
          said['success'] != true ||
          (said['username'] != null && said['username'] != handle)) {
        throw const FormatException('Unconfirmed username');
      }
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _saving = false;
        _free = null;
        _refusal = plainError(e);
        _others = switch (e) {
          ApiException(body: {'suggestions': final Object? given}) =>
            NewHandleRules.suggestions(given),
          _ => const [],
        };
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    // It is theirs now; a failed read only leaves the old line until the next.
    await ref.read(authProvider).fetchUserDetails();
    if (mounted) widget.onDone();
  }

  void _take(String name) {
    _typed.text = name;
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final word = _refusal ?? (_free == null ? null : '@$_free is free.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Username',
          child: TextField(
            key: const ValueKey('username-field'),
            controller: _typed,
            enabled: !_saving,
            autofocus: widget.autofocus,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onChanged: (_) => _changed(),
            onSubmitted: (_) => _save(),
            style: AzText.title.copyWith(color: colors.textPrimary),
            decoration: InputDecoration(
              hintText: 'your_name',
              hintStyle: AzText.title.copyWith(color: colors.textTertiary),
              prefixText: _typed.text.trimLeft().startsWith('@') ? null : '@',
              prefixStyle: AzText.title.copyWith(color: colors.textSecondary),
              filled: true,
              fillColor: colors.softSurface,
              contentPadding: const EdgeInsets.all(16),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        // Keep the rules visible until the server or form has feedback.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 20),
            child: Semantics(
              liveRegion: true,
              child: word == null
                  ? Text(
                      NewHandleRules.help,
                      style: AzText.bodyS.copyWith(color: colors.textSecondary),
                    )
                  // In the page's own ink: green and red cannot be read on
                  // every card colour, so the picture says which it is.
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          _refusal != null
                              ? HugeIconsStroke.alertCircle
                              : HugeIconsSolid.checkmarkCircle02,
                          size: 18,
                          color: colors.textPrimary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            word,
                            style: AzText.bodyS.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        if (_others.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final name in _others)
                  ActionChip(
                    label: Text('@$name'),
                    onPressed: () => _take(name),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        AzamanButton(
          key: const ValueKey('username-save'),
          label: widget.button,
          fullWidth: true,
          size: AzamanButtonSize.large,
          isLoading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}
