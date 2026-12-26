// lib/business_page/page_steps.dart
// =============================================================================
// Two questions of "Your page" that need a page of their own: the words at the
// top, and what stands first. Both answer the editor; nothing is saved here.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/picture_row.dart' show OnePicture;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_page/page_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Leaves with the words; empty gives the look its own words back.
class PageWordsStep extends StatefulWidget {
  const PageWordsStep({super.key, required this.now, this.own});

  final String now;

  /// What the look says when nobody wrote anything.
  final String? own;

  @override
  State<PageWordsStep> createState() => _PageWordsStepState();
}

class _PageWordsStepState extends State<PageWordsStep> {
  late final _words = TextEditingController(text: widget.now);

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(
    context,
  ).pop(_words.text.trim().replaceAll(RegExp(r'\s+'), ' '));

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Words',
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          'What stands at the top?',
          look: look,
          under: widget.own == null
              ? 'A few words. You can leave it empty.'
              : 'A few words. Leave it empty and it says “${widget.own}”.',
        ),
        StepField(
          key: const ValueKey('page-heading'),
          tone: tone,
          look: look,
          controller: _words,
          label: 'Your headline',
          autofocus: true,
          only: [
            // Signs that turn a line around, or that nobody can see.
            FilteringTextInputFormatter.deny(
              RegExp(
                r'[\p{Cc}\p{Zl}\p{Zp}\u202A-\u202E\u2066-\u2069]',
                unicode: true,
              ),
            ),
            LengthLimitingTextInputFormatter(kPageHeading),
          ],
          onChanged: () {},
          onDone: _done,
        ),
        StepButtons(
          nextKey: const ValueKey('page-heading-done'),
          look: look,
          label: 'See it',
          onNext: _done,
        ),
      ],
    ),
  );
}

/// Leaves with what stands first, in the order it was tapped.
class PageFirstStep extends ConsumerStatefulWidget {
  const PageFirstStep({super.key, required this.businessId, required this.now});

  final String businessId;
  final List<String> now;

  @override
  ConsumerState<PageFirstStep> createState() => _PageFirstStepState();
}

class _PageFirstStepState extends ConsumerState<PageFirstStep> {
  late final _first = [...widget.now];
  final _word = TextEditingController();
  Timer? _typing;
  Look _look = const Look();

  @override
  void dispose() {
    _typing?.cancel();
    _word.dispose();
    super.dispose();
  }

  void _typed() {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _look = Look(word: _word.text.trim()));
    });
  }

  void _tap(String id) {
    final had = _first.contains(id);
    if (!had && _first.length >= kPageFirst) {
      AzamanHaptics.warn();
      say(context, '$kPageFirst can stand first. Take one away.');
      return;
    }
    AzamanHaptics.toggle();
    setState(() => had ? _first.remove(id) : _first.add(id));
  }

  @override
  Widget build(BuildContext context) {
    final key = (widget.businessId, _look);
    final read = ref.watch(goodsProvider(key));
    return SettingsPage(
      title: 'First',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'What should people see first?',
            look: look,
            under: _first.isEmpty
                ? 'Tap up to $kPageFirst, in the order you want them.'
                : '${_first.length} of $kPageFirst chosen. Tap one again to '
                      'take it away.',
          ),
          StepField(
            key: const ValueKey('page-first-word'),
            tone: tone,
            look: look,
            controller: _word,
            label: 'Find by name',
            onChanged: _typed,
            onDone: () => FocusScope.of(context).unfocus(),
          ),
          StepButtons(
            nextKey: const ValueKey('page-first-done'),
            look: look,
            label: _first.isEmpty ? 'Keep my own order' : 'See it',
            onNext: () => Navigator.of(context).pop([..._first]),
          ),
          ...read.when(
            skipLoadingOnReload: true,
            loading: () => const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: AzTurning(size: 26)),
              ),
            ],
            error: (e, _) => [
              SettingsProblem(
                tone: tone,
                text: plainError(e),
                onRetry: () => ref.invalidate(goodsProvider(key)),
              ),
            ],
            data: (list) => _goods(tone, look, list),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  List<Widget> _goods(AzTwoTone tone, SettingsLook look, GoodsList list) {
    if (list.goods.isEmpty) {
      return [
        SettingsNote(
          _look.word.isEmpty
              ? 'You sell nothing here yet. Add it under Products first.'
              : 'Nothing is called “${_look.word}”.',
          look: look,
        ),
      ];
    }
    return [
      SettingsCard(
        tone: tone,
        children: [
          for (final g in list.goods)
            Semantics(
              selected: _first.contains(g.id),
              child: ListTile(
                key: ValueKey('page-first-${g.id}'),
                minTileHeight: 60,
                leading: OnePicture(url: g.picture, look: look, side: 44),
                title: Text(
                  g.name,
                  style: TextStyle(
                    color: look.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: g.price == null
                    ? null
                    : Text(
                        cedis(g.price),
                        style: TextStyle(color: look.quietInk, fontSize: 12.5),
                      ),
                trailing: _Place(look: look, place: _first.indexOf(g.id) + 1),
                onTap: () => _tap(g.id),
              ),
            ),
        ],
      ),
      if (list.next != null)
        SettingsNote('There are more. Type a word to find it.', look: look),
    ];
  }
}

/// Its number in the row, or an empty ring.
class _Place extends StatelessWidget {
  const _Place({required this.look, required this.place});

  final SettingsLook look;
  final int place;

  @override
  Widget build(BuildContext context) => Container(
    width: 30,
    height: 30,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      color: place > 0 ? look.solid : Colors.transparent,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(
          color: place > 0 ? look.solid : look.quietInk.withValues(alpha: 0.4),
          width: 1.5,
        ),
      ),
    ),
    child: place > 0
        ? Text(
            '$place',
            style: TextStyle(
              color: look.onSolid,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          )
        : null,
  );
}
