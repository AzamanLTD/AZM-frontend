// lib/business_page/page_preview.dart
// =============================================================================
// The customer's own page, shown small to the business. It is the real page
// with today's goods, not a drawing. It scrolls under a finger and does nothing
// else: a tap belongs to the editor, so no order, chat or link starts here.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_page/page_data.dart';
import 'package:azaman/marketplace/fuel/pump_note_page.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';

/// The page is laid out for a phone this wide, whatever phone shows it.
const kPageWidth = 390.0;

/// What the page is seen through: small with round corners and a soft shadow,
/// square and flat when it fills the screen ([t] is 1).
class PageGlass extends StatelessWidget {
  const PageGlass({
    super.key,
    required this.t,
    required this.dark,
    required this.page,
    required this.child,
  });

  final double t;
  final bool dark;

  /// How large the page is laid out.
  final Size page;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(30 * (1 - t)),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: t == 1
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: (dark ? 0.5 : 0.16) * (1 - t),
                  ),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: FittedBox(
          fit: BoxFit.fitWidth,
          alignment: Alignment.topCenter,
          clipBehavior: Clip.hardEdge,
          child: SizedBox.fromSize(size: page, child: child),
        ),
      ),
    );
  }
}

class PagePreview extends ConsumerWidget {
  const PagePreview({
    super.key,
    required this.desk,
    required this.look,
    required this.large,
    required this.bottom,
    required this.onTap,
  });

  final PageDesk desk;
  final PageLook look;
  final bool large;

  /// What the nav band covers when the page fills the screen.
  final double bottom;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    button: true,
    label: large
        ? 'Your page. Tap to go back to the tools.'
        : 'Your page as customers see it. Tap to fill the screen.',
    onTap: onTap,
    excludeSemantics: true,
    child: MediaQuery(
      data: MediaQuery.of(context).copyWith(
        size: const Size(kPageWidth, 844),
        padding: EdgeInsets.only(bottom: large ? bottom : 0),
        viewPadding: EdgeInsets.zero,
        viewInsets: EdgeInsets.zero,
      ),
      child: ExcludeFocus(
        child: HeroMode(
          enabled: false,
          child: PrimaryScrollController.none(
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(child: _page(context, ref)),
                ),
                // Above the page and seen through by a drag: of all who want
                // the tap, the first one asked gets it.
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('page-glass'),
                    behavior: HitTestBehavior.translucent,
                    onTap: onTap,
                    onLongPress: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _page(BuildContext context, WidgetRef ref) {
    if (desk.kind != 'FUEL') {
      return BusinessProfileScreen(
        bizId: desk.code,
        publishedDesign: look.design,
        service: BusinessService(apiClient: ref.watch(apiClientProvider)),
        asPreview: true,
      );
    }
    final colors = ref.watch(themeProvider).colors;
    Widget middle(Widget child) => ColoredBox(
      color: colors.background,
      child: Center(
        child: Padding(padding: const EdgeInsets.all(40), child: child),
      ),
    );
    Widget words(String text) => middle(
      Text(
        text,
        textAlign: TextAlign.center,
        style: AzText.title.copyWith(color: colors.textSecondary),
      ),
    );
    return ref
        .watch(
          pageStationProvider((businessId: desk.businessId, bizId: desk.code)),
        )
        .when(
          loading: () => middle(const AzTurning(size: 30)),
          error: (e, _) => words(plainError(e)),
          data: (station) => station == null
              ? words('Add a station first. Then its pump page shows here.')
              : PumpNotePage(
                  businessId: desk.businessId,
                  station: station.place,
                  title: desk.businessName ?? station.place.label,
                  asPreview: true,
                  brand: desk.brand == null ? null : Color(desk.brand!),
                  design: look.design,
                ),
        );
  }
}
