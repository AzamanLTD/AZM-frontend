// lib/business_place/tables_screen.dart
// =============================================================================
// THE TABLES OF A BRANCH: add one, show or change the code on it, take one
// away.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_place/place_data.dart';
import 'package:azaman/business_place/place_steps.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';

class TablesScreen extends ConsumerWidget {
  const TablesScreen({
    super.key,
    required this.businessId,
    required this.branchId,
  });

  final String businessId;
  final String branchId;

  /// "Table 5" after "Table 4"; empty when their names do not count up.
  static String nextName(List<TableOf> tables) {
    if (tables.isEmpty) return 'Table 1';
    var highest = 0;
    for (final t in tables) {
      final m = RegExp(r'^Table (\d+)$').firstMatch(t.name);
      final n = int.tryParse(m?.group(1) ?? '') ?? 0;
      if (n > highest) highest = n;
    }
    return highest == 0 ? '' : 'Table ${highest + 1}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(branchesProvider(businessId));
    final branch = read.valueOrNull?.where((b) => b.id == branchId).firstOrNull;
    final mayCode =
        ref
            .watch(placeProvider(businessId))
            .valueOrNull
            ?.can('restaurant.tables.manage') ??
        false;
    final tables = branch?.tables ?? const <TableOf>[];
    void go(Widget page) => pushWithHorizontalTransition<void>(context, page);
    return SettingsPage(
      title: 'Tables',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (branch != null && tables.isEmpty)
            SettingsNote(
              'No tables yet. With tables, an order says where it goes, and '
              'guests can order from the code on their table.',
              look: look,
            ),
          if (tables.isNotEmpty) ...[
            SettingsCard(
              tone: tone,
              children: [
                for (final t in tables)
                  SettingsRow(
                    key: ValueKey('table-${t.id}'),
                    look: look,
                    icon: HugeIconsStroke.restaurantTable,
                    title: t.name,
                    onTap: () => go(
                      TableScreen(
                        businessId: businessId,
                        table: t,
                        mayCode: mayCode,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (branch != null)
            SettingsButton(
              key: const ValueKey('table-add'),
              look: look,
              solid: true,
              icon: HugeIconsStroke.add01,
              label: 'Add a table',
              onTap: () => go(
                FactStep(
                  businessId: businessId,
                  title: 'Add a table',
                  asks: 'What do you call it?',
                  label: 'For example Table 4, or Terrace',
                  start: nextName(tables),
                  least: 1,
                  send: (api, typed) => api.addTable(branchId, typed),
                ),
              ),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

final _codeProvider = FutureProvider.autoDispose
    .family<String, (String, String)>(
      (ref, key) => ref.watch(placeApiProvider(key.$1)).tableCode(key.$2),
    );

class TableScreen extends ConsumerStatefulWidget {
  const TableScreen({
    super.key,
    required this.businessId,
    required this.table,
    required this.mayCode,
  });

  final String businessId;
  final TableOf table;
  final bool mayCode;

  @override
  ConsumerState<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends ConsumerState<TableScreen> {
  bool _busy = false;

  (String, String) get _key => (widget.businessId, widget.table.id);

  Future<bool> _act(
    Future<void> Function(PlaceApi api) act,
    String done,
  ) async {
    setState(() => _busy = true);
    var worked = false;
    try {
      await act(ref.read(placeApiProvider(widget.businessId)));
      worked = true;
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
    if (mounted) setState(() => _busy = false);
    return worked;
  }

  Future<void> _newCode() async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'A new code for ${widget.table.name}?',
      message:
          'The code on the table now stops working at once. Print the new one '
          'and put it there.',
      confirmLabel: 'Make a new code',
      cancelLabel: 'Keep this one',
    );
    if (yes != true || !mounted) return;
    await _act((api) => api.newTableCode(widget.table.id), 'A new code.');
    ref.invalidate(_codeProvider(_key));
  }

  Future<void> _remove() async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Take ${widget.table.name} away?',
      message: 'Past orders stay. You can add it again under the same name.',
      confirmLabel: 'Take it away',
      cancelLabel: 'Keep it',
      destructive: true,
    );
    if (yes != true || !mounted) return;
    final gone = await _act(
      (api) => api.removeTable(widget.table.id),
      '${widget.table.name} is taken away.',
    );
    if (!gone || !mounted) return;
    readPlaceAgain(ref, widget.businessId);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.mayCode ? ref.watch(_codeProvider(_key)) : null;
    return SettingsPage(
      title: widget.table.name,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (code != null)
            code.when(
              skipError: true,
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: AzTurning(size: 26)),
              ),
              error: (e, _) => SettingsProblem(
                tone: tone,
                text: plainError(e),
                onRetry: () => ref.invalidate(_codeProvider(_key)),
              ),
              data: (address) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(40),
                      child: Container(
                        key: const ValueKey('table-code'),
                        color: Colors.white,
                        padding: const EdgeInsets.all(20),
                        child: QrImageView(
                          data: address,
                          size: 200,
                          semanticsLabel: 'The code of ${widget.table.name}',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SettingsNote(
                    'Guests point their phone at it to order from '
                    '${widget.table.name}.',
                    look: look,
                  ),
                  SettingsButton(
                    key: const ValueKey('table-share'),
                    look: look,
                    solid: true,
                    icon: HugeIconsStroke.share01,
                    label: 'Send it to print',
                    onTap: () => SharePlus.instance.share(
                      ShareParams(text: '${widget.table.name}: $address'),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
              ),
            ),
          SettingsCard(
            tone: tone,
            children: [
              if (widget.mayCode)
                SettingsRow(
                  key: const ValueKey('table-new-code'),
                  look: look,
                  icon: HugeIconsStroke.refresh,
                  title: 'Make a new code',
                  subtitle: 'When somebody misuses the old one',
                  onTap: _busy ? null : _newCode,
                ),
              SettingsRow(
                key: const ValueKey('table-remove'),
                look: look,
                icon: HugeIconsStroke.delete02,
                title: 'Take it away',
                danger: true,
                onTap: _busy ? null : _remove,
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
