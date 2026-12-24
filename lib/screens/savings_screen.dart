import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/savings_overview_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/vault/vault_list_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/home/money_lock_surface.dart';
import 'package:azaman/widgets/savings_goal_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

// =============================================================================
// SAVE — the member's savings, in Home's two tones.
//
// Upper (the mode's panel): the total saved in cedi, the next deposit the
// server has scheduled, and the four things this page is for (deposit, new
// goal, vaults, susu) as one row of actions.
// Lower (the card's tone): every goal as a card with a progress ring.
//
// Figures come from the savings overview only (GET /savings/overview). An
// unknown figure is a dash, never 0; a failed read says so; a ring is drawn
// only when both the saved and the target amounts are known AND money is
// visible; MoneyText hides every amount while money is locked.
// =============================================================================

class SavingsScreen extends ConsumerStatefulWidget {
  const SavingsScreen({super.key});

  @override
  ConsumerState<SavingsScreen> createState() => _SavingsScreenState();
}

class _SavingsScreenState extends ConsumerState<SavingsScreen> {
  // NEW-HOME audit: the overview now lives in the shared cached provider —
  // the SAME signal the Home "Save" notice reads when it already exists —
  // so Savings and Home never disagree, and Home never fetches.
  Map<String, dynamic>? get _overview =>
      ref.watch(savingsOverviewProvider).valueOrNull?.data;
  bool get _isLoading =>
      ref.watch(savingsOverviewProvider.select((a) => a.isLoading));

  /// The overview could not be loaded and there is nothing cached: every
  /// figure is unknown, and the screen says so instead of showing 0.
  bool get _failed =>
      _overview == null &&
      ref.watch(savingsOverviewProvider.select((a) => a.hasError));

  Future<void> _fetchOverview() =>
      ref.read(savingsOverviewProvider.notifier).reload();

  @override
  Widget build(BuildContext context) {
    // SavingsScreen is mounted bare by the /savings route (Home "Save" ->
    // context.push('/savings')). The frame owns a Scaffold, which is the
    // Material host every Text needs (without one, Text falls back to the
    // debug style: yellow double underline + monospace).
    return AzTwoToneFrame(
      doodles: DoodlePage.save,
      title: 'Save',
      titleKey: const ValueKey('savings-title'),
      scrollKey: const ValueKey('savings-scroll'),
      onRefresh: _fetchOverview,
      upper: (context, tone) => _buildUpper(tone),
      lower: (context, tone) => _buildLower(tone),
    );
  }

  // ── UPPER ──────────────────────────────────────────────────────────────

  Widget _buildUpper(AzTwoTone tone) {
    final colors = tone.upper;
    final loading = _isLoading && _overview == null;
    // An unknown total is a dash, never 0.00: a missing or failed overview
    // must not tell the member they have saved nothing. MoneyText masks the
    // figure while money is locked (this screen is reachable from search
    // and notifications without passing Home).
    final total = (_overview?['totalSavedGhs'] as num?)?.toDouble();
    final next = _nextDue();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Total saved',
            style: AzText.bodyS.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                'GHS',
                style: AzText.money(
                  colors.textSecondary,
                  size: 17,
                  weight: FontWeight.w700,
                  tracking: 0,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: loading
                    ? _LoadingBar(color: tone.chipFill, width: 160, height: 34)
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: MoneyText(
                          total == null ? '—' : _formatAmount(total),
                          key: const ValueKey('savings-total'),
                          style: AzText.money(
                            colors.textPrimary,
                            size: 40,
                            tracking: -1.2,
                          ),
                        ),
                      ),
              ),
            ],
          ),
          if (_failed) ...[
            const SizedBox(height: 8),
            Text(
              "Couldn't load your savings. Pull down to try again.",
              key: const ValueKey('savings-load-failed'),
              style: AzText.bodyS.copyWith(color: colors.textSecondary),
            ),
          ] else if (next != null) ...[
            const SizedBox(height: 10),
            _NextDepositLine(
              colors: colors,
              chipFill: tone.chipFill,
              name: next.name,
              amount: next.amount == null ? null : _formatAmount(next.amount!),
              when: _shortDate(next.due),
            ),
          ],
          const SizedBox(height: 24),
          AzFrameActionRow(
            children: [
              AzFrameAction(
                key: const ValueKey('savings-action-deposit'),
                icon: HugeIconsSolid.moneyAdd01,
                label: 'Deposit',
                semanticLabel: 'Deposit money into your savings',
                primary: true,
                onTap: () => context.push('/deposit'),
              ),
              AzFrameAction(
                key: const ValueKey('savings-action-new-goal'),
                icon: HugeIconsSolid.flag01,
                label: 'New goal',
                semanticLabel: 'Create a savings goal',
                onTap: _showCreateGoalSheet,
              ),
              AzFrameAction(
                key: const ValueKey('savings-action-vaults'),
                icon: HugeIconsSolid.safeBox,
                label: 'Vaults',
                semanticLabel: 'Open your vaults',
                onTap: () => pushWithVerticalTransition(
                  context,
                  const VaultListScreen(),
                ),
              ),
              AzFrameAction(
                key: const ValueKey('savings-action-susu'),
                icon: HugeIconsSolid.userGroup,
                label: 'Susu',
                semanticLabel: 'Open your Susu groups',
                onTap: () => context.push('/susu'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The soonest deposit the server lists as due (`upcomingDues`, the next
  /// seven days). Nothing is derived on the device.
  ({String name, double? amount, DateTime due})? _nextDue() {
    final raw = _overview?['upcomingDues'];
    if (raw is! List || raw.isEmpty) return null;
    final first = raw.first;
    if (first is! Map) return null;
    final due = DateTime.tryParse('${first['dueDate'] ?? ''}');
    if (due == null) return null;
    return (
      name: first['name']?.toString() ?? 'Goal',
      amount: (first['amount'] as num?)?.toDouble(),
      due: due.toLocal(),
    );
  }

  // ── LOWER ──────────────────────────────────────────────────────────────

  Widget _buildLower(AzTwoTone tone) {
    final goals = SavingsOverview(_overview ?? const {}).goals;
    final canViewMoney = ref.watch(
      moneyAccessProvider.select((m) => m.canViewMoney),
    );
    final loading = _isLoading && _overview == null;

    Widget content;
    if (loading) {
      content = Column(
        children: [
          for (var i = 0; i < 3; i++) ...[
            _LoadingBar(color: tone.lowerCard, height: 84),
            const SizedBox(height: 10),
          ],
        ],
      );
    } else if (_failed) {
      // Unknown is not "no goals": say it could not load instead of
      // showing an empty list.
      content = AzFrameCard(
        child: Text(
          'Your goals could not be loaded.',
          key: const ValueKey('savings-goals-failed'),
          style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
        ),
      );
    } else if (goals.isEmpty) {
      content = AzFrameCard(
        key: const ValueKey('savings-goals-empty'),
        onTap: _showCreateGoalSheet,
        semanticLabel: 'No goals yet. Create a savings goal',
        child: Row(
          children: [
            Icon(HugeIconsSolid.flag01, color: tone.lowerInk, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No goals yet. Set a target and save toward it.',
                style: AzText.body.copyWith(color: tone.lowerInk),
              ),
            ),
            Icon(HugeIconsSolid.arrowRight01, color: tone.lowerInk, size: 18),
          ],
        ),
      );
    } else {
      content = Column(
        children: [
          for (final goal in goals) ...[
            _GoalCard(
              tone: tone,
              goal: goal,
              canViewMoney: canViewMoney,
              formatAmount: _formatAmount,
              formatDate: _shortDate,
              onTap: () {
                HapticFeedback.selectionClick();
                SavingsGoalSheet.show(
                  context,
                  goal: goal,
                  onChanged: _fetchOverview,
                );
              },
            ),
            const SizedBox(height: 10),
          ],
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzFrameSectionLabel(
            'Your goals',
            trailing: goals.isEmpty ? null : '${goals.length}',
          ),
          content,
        ],
      ),
    );
  }

  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _shortDate(DateTime d) => '${d.day} ${_months[d.month - 1]}';

  static String _formatAmount(double value) {
    final fixed = value.toStringAsFixed(2);
    final parts = fixed.split('.');
    final intPart = parts[0];
    final buffer = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) buffer.write(',');
      buffer.write(intPart[i]);
    }
    return '${buffer.toString()}.${parts[1]}';
  }

  void _showCreateGoalSheet() {
    HapticFeedback.mediumImpact();
    // NEW-B: Panel weight. A four-field form with a keyboard and a Create
    // commit — past the whisper ceiling, and the commit must survive the
    // keyboard opening.
    AzamanSheet.showPanel<void>(
      context,
      builder: (_, scrollController) => _CreateGoalSheet(
        onCreated: _fetchOverview,
        scrollController: scrollController,
      ),
    );
  }
}

// =============================================================================
// CREATE GOAL BOTTOM SHEET
// =============================================================================
class _CreateGoalSheet extends ConsumerStatefulWidget {
  final VoidCallback onCreated;

  /// The Panel's own scroll controller, supplied by the show call.
  final ScrollController scrollController;

  const _CreateGoalSheet({
    required this.onCreated,
    required this.scrollController,
  });

  @override
  ConsumerState<_CreateGoalSheet> createState() => _CreateGoalSheetState();
}

class _CreateGoalSheetState extends ConsumerState<_CreateGoalSheet> {
  final _nameController = TextEditingController(text: 'My Savings');
  final _targetController = TextEditingController();
  final _amountController = TextEditingController();
  String _frequency = 'WEEKLY';
  bool _isLocked = true;
  bool _isSubmitting = false;

  static const List<String> _frequencies = [
    'DAILY',
    'WEEKLY',
    'BIWEEKLY',
    'MONTHLY',
  ];

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    final target = double.tryParse(_targetController.text.trim());
    final amount = double.tryParse(_amountController.text.trim());

    if (name.isEmpty || target == null || amount == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a goal name, target, and deposit amount.'),
        ),
      );
      return;
    }

    if (target <= 0 || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Target and deposit amount must be greater than zero.'),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final response = await apiClient.post('/savings/goals', {
        'name': name,
        'targetAmountGhs': target,
        'frequencyAmount': amount,
        'frequency': _frequency,
        'isLocked': _isLocked,
      });

      if (response.statusCode == 201) {
        widget.onCreated();
        if (mounted) Navigator.pop(context);
        HapticFeedback.heavyImpact();
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              moneyOutFailureText(e, action: 'transfer', sameKeyRetry: false),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final primaryTextOnAccent = colors.isDark ? Colors.black : Colors.white;
    // NEW-B: the weight owns surface, radius, safe-area and the handle, so
    // the old Container + SafeArea + handle bar are deleted. The Create row
    // is pinned below the scroll area (§I.8.3) — this form is keyboard-bound
    // and the keyboard will otherwise cover the commit.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: SingleChildScrollView(
              controller: widget.scrollController,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Create savings goal',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _GoalTextField(
                    colors: colors,
                    controller: _nameController,
                    label: 'Goal name',
                    hint: 'Emergency fund',
                    textCapitalization: TextCapitalization.words,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _GoalTextField(
                          colors: colors,
                          controller: _targetController,
                          label: 'Target',
                          hint: '1,500',
                          prefixText: 'GHS ',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.]'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _GoalTextField(
                          colors: colors,
                          controller: _amountController,
                          label: 'Deposit',
                          hint: '100',
                          prefixText: 'GHS ',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.]'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Frequency',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _frequencies
                        .map(
                          (frequency) => _FrequencyChip(
                            colors: colors,
                            label: frequency,
                            selected: _frequency == frequency,
                            onTap: () => setState(() => _frequency = frequency),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  _LockGoalCard(
                    colors: colors,
                    isLocked: _isLocked,
                    onChanged: (value) => setState(() => _isLocked = value),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Create pinned (§I.8.3).
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isSubmitting ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: primaryTextOnAccent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _isSubmitting
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: primaryTextOnAccent,
                      ),
                    )
                  : const Text(
                      'Create goal',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _targetController.dispose();
    _amountController.dispose();
    super.dispose();
  }
}

class _GoalTextField extends StatelessWidget {
  final AzamanColors colors;
  final TextEditingController controller;
  final String label;
  final String hint;
  final String? prefixText;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextCapitalization textCapitalization;

  const _GoalTextField({
    required this.colors,
    required this.controller,
    required this.label,
    required this.hint,
    this.prefixText,
    this.keyboardType,
    this.inputFormatters,
    this.textCapitalization = TextCapitalization.none,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          textCapitalization: textCapitalization,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            hintText: hint,
            prefixText: prefixText,
            prefixStyle: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
            filled: true,
            fillColor: colors.card,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: colors.divider),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: colors.accent.withValues(alpha: 0.35),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FrequencyChip extends StatelessWidget {
  final AzamanColors colors;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FrequencyChip({
    required this.colors,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? colors.accent.withValues(alpha: 0.12) : colors.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? colors.accent.withValues(alpha: 0.28)
                : colors.divider,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? colors.accent : colors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.1,
          ),
        ),
      ),
    );
  }
}

class _LockGoalCard extends StatelessWidget {
  final AzamanColors colors;
  final bool isLocked;
  final ValueChanged<bool> onChanged;

  const _LockGoalCard({
    required this.colors,
    required this.isLocked,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final highlight = isLocked ? colors.accent : colors.textSecondary;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isLocked
              ? colors.accent.withValues(alpha: 0.16)
              : colors.divider,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isLocked
                  ? colors.accent.withValues(alpha: 0.10)
                  : colors.softSurface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.lock_outline, color: highlight, size: 16),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Lock funds until target reached',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  isLocked
                      ? '2% penalty on early withdrawal'
                      : 'Withdraw before target if needed',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: isLocked,
            onChanged: onChanged,
            activeThumbColor: colors.surface,
            activeTrackColor: colors.accent,
            inactiveThumbColor: colors.surface,
            inactiveTrackColor: colors.divider,
          ),
        ],
      ),
    );
  }
}

/// The next deposit the server lists, as one quiet line under the total.
class _NextDepositLine extends StatelessWidget {
  const _NextDepositLine({
    required this.colors,
    required this.chipFill,
    required this.name,
    required this.amount,
    required this.when,
  });

  final AzamanColors colors;
  final Color chipFill;
  final String name;

  /// Formatted, or null when unknown.
  final String? amount;
  final String when;

  @override
  Widget build(BuildContext context) {
    final style = AzText.bodyS.copyWith(
      color: colors.textSecondary,
      fontWeight: FontWeight.w600,
    );
    return Container(
      key: const ValueKey('savings-next-deposit'),
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      decoration: BoxDecoration(
        color: chipFill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            HugeIconsSolid.calendar03,
            size: 14,
            color: colors.textSecondary,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Next deposit $when · $name',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          if (amount != null) ...[
            Text(' · GHS ', style: style),
            MoneyText(amount!, style: style),
          ],
        ],
      ),
    );
  }
}

/// One savings goal on the lower tone: a progress ring, the name, the saved
/// and target amounts, and what happens next.
class _GoalCard extends StatelessWidget {
  const _GoalCard({
    required this.tone,
    required this.goal,
    required this.canViewMoney,
    required this.formatAmount,
    required this.formatDate,
    required this.onTap,
  });

  final AzTwoTone tone;
  final Map<String, dynamic> goal;
  final bool canViewMoney;
  final String Function(double) formatAmount;
  final String Function(DateTime) formatDate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = goal['name']?.toString() ?? 'Goal';
    final status = goal['status']?.toString().toUpperCase();
    final locked = goal['isLocked'] == true;
    // Progress is a ratio of a balance: hidden while money is locked, and
    // unknown (no arc, no percent) when either figure is missing. It is never
    // computed against an invented target.
    final current = (goal['currentAmountGhs'] as num?)?.toDouble();
    final target = (goal['targetAmountGhs'] as num?)?.toDouble();
    final progress =
        canViewMoney && current != null && target != null && target > 0
        ? (current / target).clamp(0.0, 1.0)
        : null;
    final due = DateTime.tryParse('${goal['nextDueDate'] ?? ''}')?.toLocal();
    final statusWord = switch (status) {
      'PAUSED' => 'Paused',
      'COMPLETED' => 'Reached',
      'CANCELLED' => 'Closed',
      _ => null,
    };
    final ink = tone.lowerInk;
    final secondary = tone.lowerSecondaryInk;
    final amountStyle = AzText.money(
      secondary,
      size: 13,
      weight: FontWeight.w600,
      tracking: 0,
      height: 1.3,
    );

    Widget amounts;
    if (!canViewMoney) {
      amounts = Text(
        'Amounts hidden while locked',
        style: AzText.bodyS.copyWith(color: secondary),
      );
    } else if (current == null) {
      amounts = Text('Saved amount unknown', style: amountStyle);
    } else {
      amounts = Text(
        target == null || target <= 0
            ? 'GHS ${formatAmount(current)} saved'
            : 'GHS ${formatAmount(current)} of ${formatAmount(target)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: amountStyle,
      );
    }

    final nextLine =
        statusWord ??
        (status == 'ACTIVE' && due != null
            ? 'Next deposit ${formatDate(due)}'
            : null);

    return AzFrameCard(
      onTap: onTap,
      semanticLabel: [
        name,
        if (progress != null) '${(progress * 100).toInt()} percent saved',
        if (nextLine != null) nextLine,
      ].join(', '),
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      child: Row(
        children: [
          AzProgressRing(
            progress: progress,
            color: ink,
            track: tone.lowerTrack,
            size: 54,
            child: progress == null
                ? Icon(HugeIconsSolid.flag01, size: 18, color: secondary)
                : Text(
                    '${(progress * 100).toInt()}%',
                    style: AzText.money(
                      ink,
                      size: 12.5,
                      weight: FontWeight.w800,
                      tracking: -0.2,
                    ),
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.title.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    if (locked) ...[
                      const SizedBox(width: 6),
                      Icon(HugeIconsSolid.lockKey, size: 13, color: secondary),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                amounts,
                if (nextLine != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    nextLine,
                    style: AzText.bodyS.copyWith(color: secondary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(HugeIconsSolid.arrowRight01, size: 18, color: secondary),
        ],
      ),
    );
  }
}

/// A still placeholder while the first read is in flight. No shimmer: an
/// endless animation would keep a settled frame from ever arriving.
class _LoadingBar extends StatelessWidget {
  const _LoadingBar({required this.color, this.width, required this.height});

  final Color color;
  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width ?? double.infinity,
      height: height,
      decoration: ShapeDecoration(
        color: color,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(height > 40 ? 40 : 18),
        ),
      ),
    );
  }
}
