import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/onboarding_conversation/conversation_models.dart'
    show HandleRules;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_button.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

/// Nobody asked this person for a username: their account was made with Google
/// or Apple, and they may still pick one, once.
bool mayChooseUsername(String? username) =>
    (username ?? '').isNotEmpty && PersonName.handle(username).isEmpty;

/// One question: what others find you by. The server decides, and the choice
/// stands (PUT /users/handle).
Future<void> showChooseUsernameSheet(BuildContext context) =>
    AzamanSheet.showPanel<void>(
      context,
      builder: (_, scroll) => _ChooseUsername(scroll),
    );

class _ChooseUsername extends ConsumerStatefulWidget {
  const _ChooseUsername(this.scroll);

  final ScrollController scroll;

  @override
  ConsumerState<_ChooseUsername> createState() => _ChooseUsernameState();
}

class _ChooseUsernameState extends ConsumerState<_ChooseUsername> {
  final _typed = TextEditingController();
  bool _saving = false;
  String? _refusal;
  List<String> _free = const [];

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final handle = HandleRules.normalise(_typed.text);
    final problem = handle.isEmpty
        ? 'Type a username.'
        : HandleRules.problemWith(handle)?.message;
    if (problem != null) {
      setState(() => _refusal = problem);
      return;
    }
    setState(() {
      _saving = true;
      _refusal = null;
      _free = const [];
    });
    try {
      await ref.read(apiClientProvider).put('/users/handle', {
        'handle': handle,
      });
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      final others = switch (e) {
        ApiException(body: {'suggestions': final List<dynamic> free}) => free,
        _ => const <dynamic>[],
      };
      setState(() {
        _saving = false;
        _refusal = plainError(e);
        _free = [for (final o in others.take(3)) '$o'];
      });
      return;
    }
    AzamanHaptics.confirm();
    // It is theirs now; a failed read only leaves the old line until the next.
    await ref.read(authProvider).fetchUserDetails();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    return SingleChildScrollView(
      controller: widget.scroll,
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        28 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Choose your username',
              style: AzText.titleL.copyWith(color: colors.textPrimary),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Friends can find you by it. You choose it once.',
            style: AzText.body.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 20),
          TextField(
            key: const ValueKey('username-field'),
            controller: _typed,
            enabled: !_saving,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            inputFormatters: [LengthLimitingTextInputFormatter(31)],
            onChanged: (_) {
              if (_refusal != null) setState(() => _refusal = null);
            },
            onSubmitted: (_) => _save(),
            style: AzText.title.copyWith(color: colors.textPrimary),
            decoration: InputDecoration(
              prefixText: '@',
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
          if (_refusal case final refusal?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  refusal,
                  style: AzText.bodyS.copyWith(color: colors.danger),
                ),
              ),
            ),
          if (_free.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final name in _free)
                    ActionChip(
                      label: Text('@$name'),
                      onPressed: () => setState(() {
                        _typed.text = name;
                        _refusal = null;
                        _free = const [];
                      }),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 20),
          AzamanButton(
            key: const ValueKey('username-save'),
            label: 'Use this username',
            fullWidth: true,
            size: AzamanButtonSize.large,
            isLoading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}
