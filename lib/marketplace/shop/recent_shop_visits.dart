import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/shop_product_page.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

/// One compact row keeps the discovery feed within reach on smaller screens.
class RecentShopVisits extends ConsumerWidget {
  const RecentShopVisits({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visits = ref.watch(shopVisitsProvider);
    if (visits.isEmpty) return const SizedBox.shrink();
    final colors = ref.watch(themeProvider).colors;
    return ListTile(
      key: const Key('recent-shop-visits'),
      leading: _Photo(visits.first),
      title: Text(
        'Recently viewed',
        style: TextStyle(
          color: colors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        visits.first.product.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: colors.textSecondary),
      ),
      trailing: Icon(HugeIconsStroke.arrowRight01, color: colors.textPrimary),
      onTap: () async {
        final navigator = Navigator.of(context);
        final account = ref.read(shopVisitAccountProvider);
        final visit = await showModalBottomSheet<ShopVisit>(
          context: context,
          backgroundColor: colors.surface,
          showDragHandle: true,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (_) => const _VisitSheet(),
        );
        if (visit == null ||
            !context.mounted ||
            ref.read(shopVisitAccountProvider) != account) {
          return;
        }
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                ShopProductPage(business: visit.seller, product: visit.product),
          ),
        );
      },
    );
  }
}

class _VisitSheet extends ConsumerStatefulWidget {
  const _VisitSheet();
  @override
  ConsumerState<_VisitSheet> createState() => _VisitSheetState();
}

class _VisitSheetState extends ConsumerState<_VisitSheet> {
  ShopVisit? loading;
  String? message;

  Future<void> _open(ShopVisit visit) async {
    if (loading != null) return;
    setState(() {
      loading = visit;
      message = null;
    });
    try {
      final current = await ref.read(refreshShopListingProvider)(
        visit.product.id,
      );
      if (!mounted || !ref.read(shopVisitsProvider).contains(visit)) return;
      if (current == null ||
          current.id != visit.product.id ||
          !current.isActive ||
          current.businessProfileId != visit.seller.id ||
          current.locationId != visit.product.locationId) {
        setState(() => message = 'This listing is no longer available here.');
        return;
      }
      Navigator.of(
        context,
      ).pop<ShopVisit>((seller: visit.seller, product: current));
    } catch (_) {
      if (mounted) {
        setState(
          () => message = 'Could not check this listing. Tap it to try again.',
        );
      }
    } finally {
      if (mounted) setState(() => loading = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visits = ref.watch(shopVisitsProvider);
    final colors = ref.watch(themeProvider).colors;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .65,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            ListTile(
              title: Text(
                'Recently viewed',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              trailing: TextButton(
                onPressed: () {
                  ref.read(shopVisitsProvider.notifier).state = const [];
                  Navigator.of(context).pop();
                },
                child: Text(
                  'Clear',
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
            ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message!,
                    style: TextStyle(color: colors.textPrimary),
                  ),
                ),
              ),
            for (final visit in visits)
              ListTile(
                key: ValueKey('recent-${visit.seller.id}-${visit.product.id}'),
                leading: _Photo(visit),
                title: Text(
                  visit.product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textPrimary),
                ),
                subtitle: Text(
                  visit.seller.businessName,
                  style: TextStyle(color: colors.textSecondary),
                ),
                trailing: loading == visit
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
                onTap: loading == null ? () => _open(visit) : null,
              ),
          ],
        ),
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo(this.visit);
  final ShopVisit visit;

  @override
  Widget build(BuildContext context) {
    final photo = visit.product.primaryImage;
    if (photo == null || photo.isEmpty) {
      return const SizedBox.square(
        dimension: 44,
        child: Icon(HugeIconsStroke.shoppingCart01),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AzamanNetworkImage(imageUrl: photo, width: 44, height: 44),
    );
  }
}
