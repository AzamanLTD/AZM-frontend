// lib/business_money/expense_screen.dart
// =============================================================================
// ONE EXPENSE: how much, what for, who wrote it down, and its paper.
//
// What was written by hand can be taken back; it stays in the list and says
// so. What Azaman wrote itself is put right where it happened, so nothing is
// offered here.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/paper_photo.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_money/expense_steps.dart';
import 'package:azaman/business_money/money_data.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ExpenseScreen extends ConsumerStatefulWidget {
  const ExpenseScreen({
    super.key,
    required this.businessId,
    required this.expense,
    this.photograph = pickPaper,
  });

  final String businessId;
  final Expense expense;
  final Photograph photograph;

  @override
  ConsumerState<ExpenseScreen> createState() => _ExpenseScreenState();
}

class _ExpenseScreenState extends ConsumerState<ExpenseScreen> {
  late bool _hasPhoto = widget.expense.hasPhoto;
  bool _sending = false;

  Expense get _e => widget.expense;
  ({String business, String expense}) get _of =>
      (business: widget.businessId, expense: _e.id);

  Future<void> _send() async {
    if (_sending) return;
    try {
      final bytes = await photographExpense(context, widget.photograph);
      if (bytes == null || !mounted) return;
      setState(() => _sending = true);
      await ref
          .read(moneyApiProvider(widget.businessId))
          .sendPhoto(_e.id, bytes);
      if (!mounted) return;
      AzamanHaptics.confirm();
      ref
        ..invalidate(expensePhotoProvider(_of))
        ..invalidate(spendingProvider);
      setState(() => _hasPhoto = true);
      say(context, 'The picture is kept with it.');
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, 'Not sent. ${plainError(e)}', problem: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _takeBack() async {
    final done = await pushWithHorizontalTransition<Object?>(
      context,
      _TakeBack(businessId: widget.businessId, expense: _e),
    );
    if (done == true && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final may =
        ref
            .watch(handsProvider(widget.businessId))
            .valueOrNull
            ?.can('finance.ledger.manage') ??
        false;
    final mine = may && _e.byHand && !_e.takenBack;
    return SettingsPage(
      title: 'Expense',
      upper: (context, tone, look) => Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              signedCedis(_e.amount),
              key: const ValueKey('expense-figure'),
              style: TextStyle(
                color: tone.upper.textPrimary,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                decoration: _e.takenBack ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              _e.name,
              if (_e.takenBack) 'Taken back',
              DateFormat('EEEE d MMMM yyyy').format(_e.at),
            ].join('\n'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.upperQuietInk,
              fontSize: 14,
              height: 1.45,
            ),
          ),
        ],
      ),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          SettingsCard(
            tone: tone,
            children: [
              if (_e.note case final note?)
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.note01,
                  title: note,
                ),
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.pencilEdit02,
                title: 'Written down by',
                value: _e.byHand ? _e.by ?? '—' : 'Azaman',
              ),
            ],
          ),
          if (!_e.byHand)
            SettingsNote(
              'Azaman wrote this when it happened. Put it right there, and it '
              'follows here.',
              look: look,
            ),
          if (_hasPhoto) ...[
            SettingsGroupTitle('The paper', look: look),
            _Paper(of: _of, tone: tone, look: look),
          ],
          if (mine) ...[
            const SizedBox(height: 14),
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  key: const ValueKey('expense-photo'),
                  look: look,
                  icon: HugeIconsStroke.camera01,
                  title: _hasPhoto
                      ? 'Take another picture'
                      : 'Add a picture of the paper',
                  trailing: _sending ? const AzTurning(size: 18) : null,
                  onTap: _sending ? null : _send,
                ),
                SettingsRow(
                  key: const ValueKey('expense-back'),
                  look: look,
                  icon: HugeIconsStroke.undo,
                  danger: true,
                  title: 'Take it back',
                  onTap: _sending ? null : _takeBack,
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// The picture, asked for only when its expense is opened. Two fingers make it
/// larger.
class _Paper extends ConsumerWidget {
  const _Paper({required this.of, required this.tone, required this.look});

  final ({String business, String expense}) of;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(expensePhotoProvider(of))
      .when(
        loading: () => const SizedBox(
          height: 180,
          child: Center(child: AzTurning(size: 24)),
        ),
        error: (e, _) => SettingsProblem(
          tone: tone,
          text: plainError(e),
          onRetry: () => ref.invalidate(expensePhotoProvider(of)),
        ),
        data: (bytes) => ClipRSuperellipse(
          borderRadius: BorderRadius.circular(24),
          child: InteractiveViewer(
            maxScale: 5,
            child: Image.memory(
              bytes,
              key: const ValueKey('expense-paper'),
              fit: BoxFit.fitWidth,
              semanticLabel: 'The paper of this expense',
              gaplessPlayback: true,
            ),
          ),
        ),
      );
}

class _TakeBack extends ConsumerStatefulWidget {
  const _TakeBack({required this.businessId, required this.expense});

  final String businessId;
  final Expense expense;

  @override
  ConsumerState<_TakeBack> createState() => _TakeBackState();
}

class _TakeBackState extends ConsumerState<_TakeBack>
    with SavesOnce<_TakeBack> {
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SettingsPage(
      title: 'Expense',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'Take back ${cedis(widget.expense.amount)}?',
            look: look,
            under:
                'It no longer counts. It stays in the list, marked as taken '
                'back, so everybody can see what happened.',
            error: error,
            errorKey: const ValueKey('expense-error'),
          ),
          StepButtons(
            nextKey: const ValueKey('expense-save'),
            look: look,
            label: 'Take it back',
            busy: busy,
            onNext: () => save(
              () => ref
                  .read(moneyApiProvider(widget.businessId))
                  .takeBack(widget.expense.id),
              done: 'Taken back.',
              after: () => readMoneyAgain(ref),
            ),
          ),
        ],
      ),
    ),
  );
}
