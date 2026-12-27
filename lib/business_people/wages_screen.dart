// lib/business_people/wages_screen.dart
// =============================================================================
// WAGES: what the team earned in a month, and who has been paid.
//
//   GET /business-os/payroll?period=2026-12
//
// Only to read. Working the month out and saying it was paid stay on the
// website. A total with a part nobody knows is a dash, never a smaller number;
// pay agreed before cedis were kept is at today's rate and says "About".
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/face_row.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

typedef WagesOf = ({String business, DateTime month});

@immutable
class Wage {
  const Wage({
    required this.id,
    required this.name,
    required this.status,
    this.picture,
    this.how,
    this.base,
    this.overtime,
    this.gross,
    this.early,
    this.net,
    this.about = false,
  });

  final String id;
  final String name;
  final String? picture;
  final String status;

  /// How the business paid it itself: CASH, MOMO or BANK.
  final String? how;
  final String? base;
  final String? overtime;
  final String? gross;
  final String? early;
  final String? net;

  /// Worked out at today's rate, not agreed in cedis.
  final bool about;

  bool get paid => status == 'PROCESSED';

  String get words => switch (status) {
    'PROCESSED' => switch (how) {
      'CASH' => 'Paid in cash',
      'MOMO' => 'Paid by mobile money',
      'BANK' => 'Paid by bank',
      _ => 'Paid',
    },
    'PENDING' => 'Not paid yet',
    'PARTIAL' => 'Partly paid',
    'FAILED' => 'The payment did not go through',
    _ => 'Not known',
  };

  static Wage read(Json j) {
    final user = readMap(readMap(j['employee'])['user']);
    final pay = readMap(j['pay']);
    return Wage(
      id: readText(j['id']) ?? '',
      name:
          readText(user['displayName']) ??
          readText(user['username']) ??
          'No name yet',
      picture: readText(user['profilePictureUrl']),
      status: readText(j['status']) ?? '',
      how: readText(readMap(readMap(j['breakdown'])['paidByHand'])['how']),
      base: readCedis(pay['base']),
      overtime: readCedis(pay['overtime']),
      gross: readCedis(pay['gross']),
      early: readCedis(pay['takenEarly']),
      net: readCedis(pay['net']),
      about: pay['approximate'] == true,
    );
  }
}

final wagesProvider = FutureProvider.autoDispose.family<List<Wage>, WagesOf>((
  ref,
  of,
) async {
  final api = BusinessApi(ref.watch(apiClientProvider), of.business);
  final body = await api.read(
    '/business-os/payroll?period=${DateFormat('yyyy-MM').format(of.month)}',
  );
  if (body['records'] is! List) {
    throw const FormatException('The wages could not be read.');
  }
  return readList(body['records'], Wage.read)
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
});

String _about(String? amount, bool about) =>
    about && amount != null ? 'About ${cedis(amount)}' : cedis(amount);

class WagesScreen extends ConsumerStatefulWidget {
  const WagesScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<WagesScreen> createState() => _WagesScreenState();
}

class _WagesScreenState extends ConsumerState<WagesScreen> {
  late DateTime _month = _thisMonth;

  DateTime get _thisMonth {
    final now = ref.read(azClockProvider)().toUtc();
    return DateTime.utc(now.year, now.month);
  }

  WagesOf get _of => (business: widget.businessId, month: _month);

  String get _title => DateFormat(
    _month.year == _thisMonth.year ? 'MMMM' : 'MMMM yyyy',
  ).format(_month);

  Future<void> _refresh() async {
    ref.invalidate(wagesProvider(_of));
    try {
      await ref.read(wagesProvider(_of).future);
    } catch (_) {
      // The page says it.
    }
  }

  void _show(int months) {
    AzamanHaptics.toggle();
    setState(() => _month = DateTime.utc(_month.year, _month.month + months));
  }

  @override
  Widget build(BuildContext context) {
    final wages = ref.watch(wagesProvider(_of));
    return SettingsPage(
      title: 'Wages',
      scrollKey: const PageStorageKey('business-wages'),
      onRefresh: _refresh,
      upper: (context, tone, look) => _upper(tone, look, wages.valueOrNull),
      lower: (context, tone, look) => wages.when(
        skipLoadingOnRefresh: true,
        skipError: true,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 60),
          child: Center(child: AzTurning(size: 26)),
        ),
        error: (e, _) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsProblem(
            tone: tone,
            text: plainError(e),
            onRetry: _refresh,
          ),
        ),
        data: (all) => _list(tone, look, all),
      ),
    );
  }

  Widget _upper(AzTwoTone tone, SettingsLook look, List<Wage>? all) {
    final ink = tone.upper.textPrimary;
    final atEnd = _month == _thisMonth;
    final nets = [for (final w in all ?? const <Wage>[]) pesewasOf(w.net)];
    final total = nets.isEmpty || nets.contains(null)
        ? null
        : fromPesewas(nets.fold(0, (sum, n) => sum + n!));
    final paid = all?.where((w) => w.paid).length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('wages-before'),
              tooltip: 'The month before',
              onPressed: () => _show(-1),
              icon: Icon(HugeIconsStroke.arrowLeft01, size: 20, color: ink),
            ),
            Expanded(
              child: Text(
                _title,
                key: const ValueKey('wages-title'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('wages-after'),
              tooltip: 'The month after',
              onPressed: atEnd ? null : () => _show(1),
              icon: Icon(
                HugeIconsStroke.arrowRight01,
                size: 20,
                color: atEnd ? ink.withValues(alpha: 0.25) : ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _about(total, all?.any((w) => w.about) ?? false),
            key: const ValueKey('wages-total'),
            semanticsLabel: total == null ? 'Not known' : null,
            maxLines: 1,
            style: TextStyle(
              color: ink,
              fontSize: 36,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          all == null || all.isEmpty
              ? ' '
              : paid == all.length
              ? 'Everybody is paid'
              : paid == 0
              ? 'Nobody is paid yet'
              : '$paid of ${all.length} people are paid',
          key: const ValueKey('wages-paid'),
          textAlign: TextAlign.center,
          style: TextStyle(color: look.upperQuietInk, fontSize: 14),
        ),
      ],
    );
  }

  Widget _list(AzTwoTone tone, SettingsLook look, List<Wage> all) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 16),
      if (all.isEmpty)
        SettingsNote(
          'The wages for $_title are not worked out. That is done on the '
          'website, under Payroll.',
          look: look,
        )
      else
        SettingsCard(
          tone: tone,
          children: [
            for (final w in all)
              FaceRow(
                key: ValueKey('wage-${w.id}'),
                look: look,
                name: w.name,
                picture: w.picture,
                detail: w.words,
                value: _about(w.net, w.about),
                trailing: HugeIconsStroke.arrowRight01,
                onTap: () => pushWithHorizontalTransition<void>(
                  context,
                  WageScreen(wage: w, month: _title),
                ),
              ),
          ],
        ),
      const SizedBox(height: 12),
    ],
  );
}

/// How one person's wage for a month was worked out.
class WageScreen extends StatelessWidget {
  const WageScreen({super.key, required this.wage, required this.month});

  final Wage wage;
  final String month;

  /// What else was taken off, only when every part of the sum is known.
  String? get _off {
    final gross = pesewasOf(wage.gross), net = pesewasOf(wage.net);
    final early = pesewasOf(wage.early);
    if (gross == null || net == null || early == null) return null;
    final off = gross - early - net;
    return off > 0 ? fromPesewas(off) : null;
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: wage.name,
    upper: (context, tone, look) => Column(
      children: [
        Text(
          month,
          style: TextStyle(
            color: tone.upper.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _about(wage.net, wage.about),
            key: const ValueKey('wage-net'),
            semanticsLabel: wage.net == null ? 'Not known' : null,
            style: TextStyle(
              color: tone.upper.textPrimary,
              fontSize: 34,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          wage.words,
          textAlign: TextAlign.center,
          style: TextStyle(color: look.upperQuietInk, fontSize: 14),
        ),
      ],
    ),
    lower: (context, tone, look) {
      bool some(String? amount) => amount == null || pesewasOf(amount) != 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.money01,
                title: 'Agreed pay',
                value: cedis(wage.base),
              ),
              if (some(wage.overtime))
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.clock01,
                  title: 'Extra hours',
                  value: cedis(wage.overtime),
                ),
              if (some(wage.early))
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.calendar03,
                  title: 'Taken early',
                  value: cedis(wage.early),
                ),
              if (_off case final off?)
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.remove01,
                  title: 'Taken off',
                  value: cedis(off),
                ),
            ],
          ),
          if (wage.about)
            SettingsNote(
              'This pay was not agreed in cedis. The figures are at today’s '
              'rate.',
              look: look,
            ),
          const SizedBox(height: 12),
        ],
      );
    },
  );
}
