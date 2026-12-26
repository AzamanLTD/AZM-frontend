import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/username_form.dart';

export 'package:azaman/widgets/username_form.dart' show mayChooseUsername;

/// One question: what others find you by. [now] is the username the person
/// chose before, or a stand-in nobody chose.
Future<void> showChooseUsernameSheet(
  BuildContext context, {
  String? now,
  String? name,
}) => AzamanSheet.showPanel<void>(
  context,
  builder: (_, scroll) => _ChooseUsername(scroll, now: now, name: name),
);

class _ChooseUsername extends ConsumerStatefulWidget {
  const _ChooseUsername(this.scroll, {this.now, this.name});

  final ScrollController scroll;
  final String? now;
  final String? name;

  @override
  ConsumerState<_ChooseUsername> createState() => _ChooseUsernameState();
}

class _ChooseUsernameState extends ConsumerState<_ChooseUsername> {
  late final String _has = PersonName.handle(widget.now);
  late bool _asking = _has.isNotEmpty;
  DateTime? _from;

  @override
  void initState() {
    super.initState();
    if (_asking) _ask();
  }

  /// May it be changed today? Said before anything is typed. Without an
  /// answer the field is there and the server decides.
  Future<void> _ask() async {
    try {
      final response = await ref.read(apiClientProvider).get('/users/handle');
      final said = jsonDecode(response.body);
      if (said is Map) _from = DateTime.tryParse('${said['mayChangeFrom']}');
    } catch (_) {
      // The server says it when they try.
    }
    if (mounted) setState(() => _asking = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final from = _from;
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
              _has.isEmpty ? 'Choose your username' : 'Change your username',
              style: AzText.titleL.copyWith(color: colors.textPrimary),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            from != null
                ? 'You are $_has. You changed it lately, so you can change it '
                      'again on ${DateFormat('d MMMM').format(from.toLocal())}.'
                : _has.isEmpty
                ? 'Friends can find you by it. You can change it later.'
                : 'You are $_has now. You can change it once in 30 days, and '
                      'nobody else can take the old one for six months.',
            style: AzText.body.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 20),
          if (_asking)
            const SizedBox(height: 120, child: Center(child: AzTurning()))
          else if (from == null)
            UsernameForm(
              colors: colors,
              start: _has.isEmpty ? usernameFromName(widget.name) : '',
              onDone: () => Navigator.of(context).pop(),
            ),
        ],
      ),
    );
  }
}
