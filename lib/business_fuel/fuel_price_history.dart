import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';

final fuelAuditAccess = FutureProvider.autoDispose.family<bool, String>((
  ref,
  business,
) async {
  final api = BusinessApi(ref.watch(apiClientProvider), business);
  final access = readMap((await api.read('/business/me'))['access']);
  final rights = readTexts(access['permissions']);
  return access['isOwner'] == true ||
      rights.contains('*') ||
      rights.contains('audit.view');
});

typedef FuelPriceRecord = ({String title, String detail});

/// A bulk audit entry records a count, without the station IDs. Today's
/// sellers cannot establish which stations participated in an earlier change.
FuelPriceRecord? fuelPriceRecord(Json row, String business) {
  final data = readMap(row['metadata']);
  const invalid = FormatException('Check the fuel price records.');
  if (data['businessProfileId'] != business) throw invalid;
  final action = row['action'];
  final bulk = action == 'FUEL_PRICE_CHANGED_EVERYWHERE';
  final removed = action == 'FUEL_BOARD_GRADE_REMOVED';
  if (!bulk && !removed && action != 'FUEL_BOARD_CHANGED') return null;
  if (!removed && !bulk && !data.containsKey('priceGhs')) return null;
  final grade = switch (data['grade']) {
    'PETROL' => 'Petrol',
    'PREMIUM' => 'Premium petrol',
    'DIESEL' => 'Diesel',
    'LPG' => 'LPG',
    _ => throw invalid,
  };
  final at = DateTime.tryParse('${row['createdAt']}');
  if (at == null || !at.isUtc) throw invalid;
  final when = DateFormat('d MMM yyyy, HH:mm:ss', 'en_US').format(at);
  final actor = readText(row['actorName']) ?? '—';
  final String where;
  if (bulk) {
    final count = data['stations'];
    if (row['targetType'] != 'BUSINESS' ||
        row['targetId'] != business ||
        count is! int ||
        count < 1) {
      throw invalid;
    }
    where = 'Bulk update · $count ${count == 1 ? 'station' : 'stations'}';
  } else {
    if (row['targetType'] != 'BUSINESS_LOCATION') throw invalid;
    where = readText(data['station']) ?? '—';
  }
  final String change;
  if (removed) {
    change = 'Grade removed';
  } else if (!bulk && data['priceGhs'] == null) {
    change = 'Price cleared';
  } else {
    final amount = readCedis(data['priceGhs']);
    if (amount == null ||
        !RegExp(r'^\d{1,6}\.\d\d$').hasMatch(amount) ||
        pesewasOf(amount)! <= 0) {
      throw invalid;
    }
    change = '${cedis(amount)} / ${grade == 'LPG' ? 'kg' : 'L'}';
  }
  return (title: '$grade · $change', detail: '$where\n$when GMT · $actor');
}

final _history = FutureProvider.autoDispose
    .family<
      ({List<FuelPriceRecord> records, bool more}),
      ({String business, int page})
    >((ref, key) async {
      final api = BusinessApi(ref.watch(apiClientProvider), key.business);
      final body = await api.read(
        '/business-os/audit-log?action=FUEL_&limit=25&page=${key.page}',
      );
      final entries = body['entries'];
      final pagination = readMap(body['pagination']);
      final pages = pagination['pages'];
      if (entries is! List ||
          pagination['page'] != key.page ||
          pages is! int ||
          pages < 0) {
        throw const FormatException('Check the fuel price records.');
      }
      return (
        records: [
          for (final row in entries)
            ?fuelPriceRecord(readMap(row), key.business),
        ],
        more: key.page < pages,
      );
    });

class FuelPriceHistory extends ConsumerStatefulWidget {
  const FuelPriceHistory({super.key, required this.businessId});
  final String businessId;

  @override
  ConsumerState<FuelPriceHistory> createState() => _FuelPriceHistoryState();
}

class _FuelPriceHistoryState extends ConsumerState<FuelPriceHistory> {
  int _page = 1;

  @override
  Widget build(BuildContext context) {
    final provider = _history((business: widget.businessId, page: _page));
    final read = ref.watch(provider);
    return SettingsPage(
      title: 'Price history',
      scrollKey: ValueKey(_page),
      onRefresh: () async {
        ref.invalidate(provider);
        try {
          await ref.read(provider.future);
        } catch (_) {
          // The error replaces the previous records below.
        }
      },
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_page > 1)
            SettingsButton(
              look: look,
              label: 'Newer records',
              onTap: () => setState(() => _page--),
            ),
          ...read.when<List<Widget>>(
            skipLoadingOnRefresh: false,
            loading: () => const [Center(child: AzTurning(size: 26))],
            error: (e, _) => [
              SettingsProblem(
                tone: tone,
                text: plainError(e),
                onRetry: () => ref.invalidate(provider),
              ),
            ],
            data: (page) => [
              SettingsNote(
                'Recorded board changes only. Bulk updates show how many '
                'stations changed. A sale may have used a different price.',
                look: look,
              ),
              const SizedBox(height: 12),
              if (page.records.isEmpty)
                SettingsNote('No price changes on this page.', look: look)
              else
                SettingsCard(
                  tone: tone,
                  children: [
                    for (final record in page.records)
                      SettingsRow(
                        look: look,
                        icon: HugeIconsStroke.clock01,
                        title: record.title,
                        subtitle: record.detail,
                      ),
                  ],
                ),
              if (page.more)
                SettingsButton(
                  key: const ValueKey('fuel-older'),
                  look: look,
                  label: 'Older records',
                  onTap: () => setState(() => _page++),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
