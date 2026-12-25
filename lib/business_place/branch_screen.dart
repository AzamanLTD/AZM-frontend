// lib/business_place/branch_screen.dart
// =============================================================================
// ONE BRANCH: when it is open, where it is, its phone, its tables. What is
// changed once in a lifetime waits below.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_place/hours_screen.dart';
import 'package:azaman/business_place/place_data.dart';
import 'package:azaman/business_place/place_steps.dart';
import 'package:azaman/business_place/tables_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';

class BranchScreen extends ConsumerStatefulWidget {
  const BranchScreen({
    super.key,
    required this.businessId,
    required this.branchId,
  });

  final String businessId;
  final String branchId;

  @override
  ConsumerState<BranchScreen> createState() => _BranchScreenState();
}

class _BranchScreenState extends ConsumerState<BranchScreen> {
  bool _more = false;
  bool _saving = false;

  String get _id => widget.businessId;

  Future<void> _change(Json fields, String done) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(placeApiProvider(_id))
          .changeBranch(widget.branchId, fields);
      if (mounted) {
        AzamanHaptics.confirm();
        say(context, done);
      }
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    }
    if (!mounted) return;
    readPlaceAgain(ref, _id);
    setState(() => _saving = false);
  }

  Future<void> _shut(Branch b, String word) async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Close ${b.name}?',
      message:
          'Customers no longer see this $word. Its past orders and bookings '
          'stay, and you can open it again.',
      confirmLabel: 'Close it',
      cancelLabel: 'Keep it open',
      destructive: true,
    );
    if (yes == true && mounted) {
      await _change({'isActive': false}, '${b.name} is closed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(branchesProvider(_id));
    final place = ref.watch(placeProvider(_id)).valueOrNull;
    final b = read.valueOrNull
        ?.where((x) => x.id == widget.branchId)
        .firstOrNull;
    final may = place?.mayBranches ?? false;
    final word = place?.branchWord ?? 'branch';
    void go(Widget page) => pushWithHorizontalTransition<void>(context, page);
    return SettingsPage(
      title: b?.name ?? '',
      onRefresh: () async {
        readPlaceAgain(ref, _id);
        try {
          await ref.read(branchesProvider(_id).future);
        } catch (_) {
          // What was read before stays on the page.
        }
      },
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (b == null)
            read.isLoading
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 60),
                    child: Center(child: AzTurning(size: 26)),
                  )
                : SettingsProblem(
                    tone: tone,
                    text: plainError(read.error ?? 'It is no longer here.'),
                    onRetry: () => readPlaceAgain(ref, _id),
                  )
          else ...[
            if (!b.running)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsNote(
                      'This $word is closed. Customers do not see it.',
                      look: look,
                    ),
                    if (may)
                      SettingsButton(
                        key: const ValueKey('branch-reopen'),
                        look: look,
                        solid: true,
                        busy: _saving,
                        label: 'Open it again',
                        onTap: () => _change({
                          'isActive': true,
                        }, '${b.name} is open again.'),
                      ),
                  ],
                ),
              ),
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  key: const ValueKey('branch-hours'),
                  look: look,
                  icon: HugeIconsStroke.clock01,
                  title: 'Opening hours',
                  subtitle: b.week.isEmpty
                      ? 'Customers cannot see when you are open'
                      : 'Today: ${hoursWords(b.hoursOn(DateTime.now().toUtc()))}',
                  value: b.week.isEmpty ? 'Not said' : null,
                  danger: b.week.isEmpty,
                  onTap: may
                      ? () => go(HoursScreen(businessId: _id, branchId: b.id))
                      : null,
                ),
                SettingsRow(
                  key: const ValueKey('branch-where'),
                  look: look,
                  icon: HugeIconsStroke.location01,
                  title: 'Where it is',
                  subtitle: b.address,
                  value: b.onMap ? null : 'Not on the map',
                  danger: !b.onMap,
                  onTap: may
                      ? () => go(
                          WhereSteps.correct(
                            businessId: _id,
                            word: word,
                            branch: b,
                          ),
                        )
                      : null,
                ),
                SettingsRow(
                  key: const ValueKey('branch-phone'),
                  look: look,
                  icon: HugeIconsStroke.call,
                  title: 'Phone',
                  value: b.phone ?? 'None',
                  onTap: may
                      ? () => go(
                          FactStep(
                            businessId: _id,
                            title: b.name,
                            asks: 'Which number do customers call?',
                            label: 'Phone number',
                            now: b.phone,
                            keyboard: TextInputType.phone,
                            send: (api, typed) =>
                                api.changeBranch(b.id, {'phoneNumber': typed}),
                          ),
                        )
                      : null,
                ),
                if ((place?.serves ?? false) && (place?.mayTables ?? false))
                  SettingsRow(
                    key: const ValueKey('branch-tables'),
                    look: look,
                    icon: HugeIconsStroke.restaurantTable,
                    title: 'Tables',
                    value: b.tables.isEmpty ? 'None' : '${b.tables.length}',
                    onTap: () =>
                        go(TablesScreen(businessId: _id, branchId: b.id)),
                  ),
              ],
            ),
            if (may) ...[
              const SizedBox(height: 14),
              SettingsCard(
                tone: tone,
                children: [
                  SettingsRow(
                    key: const ValueKey('branch-more'),
                    look: look,
                    icon: HugeIconsStroke.settings02,
                    title: 'More',
                    trailing: Icon(
                      _more
                          ? HugeIconsStroke.arrowUp01
                          : HugeIconsStroke.arrowDown01,
                      size: 16,
                      color: look.quietInk,
                    ),
                    onTap: () => setState(() => _more = !_more),
                  ),
                  if (_more) ...[
                    SettingsRow(
                      key: const ValueKey('branch-name'),
                      look: look,
                      icon: HugeIconsStroke.text,
                      title: 'Name',
                      value: b.name,
                      onTap: () => go(
                        FactStep(
                          businessId: _id,
                          title: b.name,
                          asks: 'What do you call this $word?',
                          label: 'Name',
                          now: b.name,
                          least: 2,
                          send: (api, typed) =>
                              api.changeBranch(b.id, {'label': typed}),
                        ),
                      ),
                    ),
                    if (b.running && !b.main)
                      SettingsRow(
                        key: const ValueKey('branch-main'),
                        look: look,
                        icon: HugeIconsStroke.star,
                        title: 'Make it the main $word',
                        subtitle: 'The one customers see first',
                        onTap: _saving
                            ? null
                            : () => _change({
                                'isPrimary': true,
                              }, '${b.name} is the main one now.'),
                      ),
                    if (b.running)
                      SettingsRow(
                        key: const ValueKey('branch-shut'),
                        look: look,
                        icon: HugeIconsStroke.cancelCircle,
                        title: 'Close this $word',
                        danger: true,
                        onTap: _saving ? null : () => _shut(b, word),
                      ),
                  ],
                ],
              ),
            ],
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
