// lib/business_page/visitors_screen.dart
// =============================================================================
// VISITORS: how many looked at the business's page, what they did there, and
// how they found it.
//
//   GET /storefront/me/analytics?days=
//
// Cedi orders at their own amounts. Older orders kept in another currency are
// not turned into cedis; the page says they are left out.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/span_choice.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

typedef VisitsOf = ({String business, int days});

const _sources = <String, (String, IconData)>{
  'qr': ('Your QR code', HugeIconsStroke.qrCode),
  'whatsapp': ('WhatsApp', HugeIconsStroke.whatsapp),
  'instagram': ('Instagram', HugeIconsStroke.instagram),
  'facebook': ('Facebook', HugeIconsStroke.facebook01),
  'tiktok': ('TikTok', HugeIconsStroke.tiktok),
  'google': ('Google', HugeIconsStroke.google),
  'direct': ('Opened directly', HugeIconsStroke.link01),
};

@immutable
class Visits {
  const Visits({
    required this.views,
    required this.sources,
    this.people,
    this.taps,
    this.products,
    this.orders,
    this.worth,
    this.otherMoney = false,
  });

  final int views;

  /// Null when the page was seen and nobody could be told apart.
  final int? people;
  final int? taps;
  final int? products;
  final int? orders;
  final String? worth;

  /// Some orders were not in cedis.
  final bool otherMoney;

  /// Most first.
  final List<({String name, int views})> sources;

  static Visits read(Json body) {
    final data = readMap(body['data']);
    final sum = readMap(data['summary']), orders = readMap(data['orderStats']);
    final worth = readMap(orders['totalOrderValueByCurrency']);
    final views = readInt(sum['totalViews']);
    if (views == null) {
      throw const FormatException('The visits could not be read.');
    }
    final people = readInt(sum['uniqueVisitors']);
    return Visits(
      views: views,
      people: views > 0 && people == 0 ? null : people,
      taps: readInt(sum['totalCTAClicks']),
      products: readInt(sum['totalProductTaps']),
      orders: readInt(orders['totalOrders']),
      worth: readCedis(worth['GHS']),
      otherMoney: (num.tryParse('${worth['USDC']}') ?? 0) > 0,
      sources: [
        for (final s in readMap(data['trafficSources']).entries)
          (name: s.key, views: readInt(s.value) ?? 0),
      ]..sort((a, b) => b.views.compareTo(a.views)),
    );
  }
}

final visitsProvider = FutureProvider.autoDispose.family<Visits, VisitsOf>(
  (ref, of) async => Visits.read(
    await BusinessApi(
      ref.watch(apiClientProvider),
      of.business,
    ).read('/storefront/me/analytics?days=${of.days}'),
  ),
);

class VisitorsScreen extends ConsumerStatefulWidget {
  const VisitorsScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<VisitorsScreen> createState() => _VisitorsScreenState();
}

class _VisitorsScreenState extends ConsumerState<VisitorsScreen> {
  int _days = 7;

  VisitsOf get _of => (business: widget.businessId, days: _days);

  Future<void> _refresh() async {
    ref.invalidate(visitsProvider(_of));
    try {
      await ref.read(visitsProvider(_of).future);
    } catch (_) {
      // The page says it.
    }
  }

  @override
  Widget build(BuildContext context) {
    final visits = ref.watch(visitsProvider(_of));
    return SettingsPage(
      title: 'Visitors',
      scrollKey: const PageStorageKey('business-visitors'),
      onRefresh: _refresh,
      upper: (context, tone, look) => _upper(tone, look, visits.valueOrNull),
      lower: (context, tone, look) => visits.when(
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
        data: (v) => _lists(tone, look, v),
      ),
    );
  }

  Widget _upper(AzTwoTone tone, SettingsLook look, Visits? v) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SpanChoice(
        tone: tone,
        look: look,
        name: 'visitors',
        spans: const {7: '7 days', 30: '30 days', 90: '90 days'},
        days: _days,
        onDays: (days) {
          AzamanHaptics.toggle();
          setState(() => _days = days);
        },
      ),
      const SizedBox(height: 14),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          _count(v?.views),
          key: const ValueKey('visitors-views'),
          semanticsLabel: v == null ? 'Not known' : null,
          style: TextStyle(
            color: tone.upper.textPrimary,
            fontSize: 38,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      Text(
        v?.views == 1
            ? 'time your page was opened'
            : 'times your page was opened',
        textAlign: TextAlign.center,
        style: TextStyle(color: look.upperQuietInk, fontSize: 14),
      ),
    ],
  );

  Widget _lists(AzTwoTone tone, SettingsLook look, Visits v) {
    final worth = (pesewasOf(v.worth) ?? 0) > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        SettingsCard(
          tone: tone,
          children: [
            SettingsRow(
              look: look,
              icon: HugeIconsStroke.userGroup,
              title: 'Different people',
              value: _count(v.people),
            ),
            SettingsRow(
              look: look,
              icon: HugeIconsStroke.package,
              title: 'Looked at something you sell',
              value: _count(v.products),
            ),
            SettingsRow(
              look: look,
              icon: HugeIconsStroke.touch01,
              title: 'Tapped a button',
              subtitle: 'Order, book, call, directions',
              value: _count(v.taps),
            ),
            SettingsRow(
              key: const ValueKey('visitors-orders'),
              look: look,
              icon: HugeIconsStroke.shoppingBag01,
              title: 'Orders placed',
              subtitle: worth ? 'Worth ${cedis(v.worth)}' : null,
              value: _count(v.orders),
            ),
          ],
        ),
        if (v.otherMoney)
          SettingsNote(
            'Some orders were not in cedis. They are counted, and their '
            'amounts are left out.',
            look: look,
          ),
        if (v.sources.isNotEmpty) ...[
          SettingsGroupTitle('How they found you', look: look),
          SettingsCard(
            tone: tone,
            children: [
              for (final s in v.sources)
                SettingsRow(
                  look: look,
                  icon: _sources[s.name]?.$2 ?? HugeIconsStroke.link01,
                  title: _sources[s.name]?.$1 ?? _plain(s.name),
                  value: _count(s.views),
                ),
            ],
          ),
        ],
        if (v.views == 0)
          SettingsNote(
            'Nobody has opened your page in these days. Share it where your '
            'customers are.',
            look: look,
          ),
        const SizedBox(height: 12),
      ],
    );
  }

  static String _count(int? n) =>
      n == null ? cedis(null) : NumberFormat.decimalPattern('en').format(n);

  static String _plain(String key) {
    final words = key.replaceAll('_', ' ').trim();
    return words.isEmpty
        ? 'Somewhere else'
        : words[0].toUpperCase() + words.substring(1);
  }
}
