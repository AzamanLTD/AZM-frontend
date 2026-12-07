// =============================================================================
// EAT STORE HEADER — the upper panel of a restaurant's store page.
//
// A restaurant's page answers "what can I eat here, now?" before anything
// else: which part of the menu the kitchen is serving, until when, how long
// food takes, and — when the customer is sitting at a table here — their
// table's running bill. Every fact comes from what the restaurant set in its
// portal (section serving times, prep times, opening hours, the table tab
// its staff opened). Nothing is invented: a fact the restaurant didn't set
// is left out, never shown as 0.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/business_hours.dart';

/// The clock the Eat header reads ("serving now", "until 15:00"). Tests and
/// screenshot captures pin it so the page is reproducible.
@visibleForTesting
DateTime Function() eatStoreClock = DateTime.now;

/// Today's opening hours at [location] as `(from, to)` strings, or null when
/// the restaurant set none (or set them in a shape we can't read).
(String, String)? todaysHours(BusinessLocation? location, DateTime now) {
  final hours = location?.operatingHours;
  if (hours == null) return null;
  final raw = hours[BusinessHours.dayKeys[now.weekday % 7]];
  if (raw is! String) return null;
  final parts = raw.split('-').map((p) => p.trim()).toList();
  if (parts.length != 2 ||
      parts.any((p) => !RegExp(r'^\d{1,2}:\d{2}$').hasMatch(p))) {
    return null;
  }
  return (parts[0], parts[1]);
}

/// The typical time the kitchen takes, from the prep times the restaurant
/// set on its dishes (the median, so one slow dish doesn't skew it). Null
/// when no dish carries one.
int? typicalPrepMinutes(MenuDocument menu) {
  final mins = [
    for (final item in menu.items)
      if (item.product.preparationMins != null) item.product.preparationMins!,
  ]..sort();
  if (mins.isEmpty) return null;
  return mins[mins.length ~/ 2];
}

/// What the headline says about the kitchen right now.
class EatServingState {
  const EatServingState({required this.headline, required this.detail});

  /// "Lunch", "Open now", "Closed".
  final String headline;

  /// "until 15:00 · food in about 20 min" — null when there's nothing true
  /// to add.
  final String? detail;

  static EatServingState of({
    required MenuDocument menu,
    required BusinessLocation? location,
    required DateTime now,
  }) {
    final open = location == null
        ? OpenState.unknown
        : BusinessHours.stateAt([location], now);
    final hours = todaysHours(location, now);
    final prep = typicalPrepMinutes(menu);
    final prepText = prep == null ? null : 'food in about $prep min';

    if (open == OpenState.closed) {
      return EatServingState(
        headline: 'Closed',
        detail: hours == null
            ? 'Browse the menu for later'
            : 'Today ${hours.$1} – ${hours.$2}',
      );
    }

    // The section the kitchen is serving right now, when sections have
    // serving times; the one ending soonest wins when several overlap.
    MenuChapter? serving;
    for (final c in menu.chapters) {
      if (!c.hasWindow || !c.servingNow) continue;
      if (serving == null ||
          c.servingUntil!.compareTo(serving.servingUntil!) < 0) {
        serving = c;
      }
    }
    final until = serving?.servingUntil ?? hours?.$2;
    final detail = [
      if (until != null) 'until $until',
      if (prepText != null) prepText,
    ].join(' · ');
    return EatServingState(
      headline:
          serving?.title ?? (open == OpenState.open ? 'Open now' : 'Menu'),
      detail: detail.isEmpty ? null : detail,
    );
  }
}

/// The upper panel. [colors] is the upper tone (dark in dark mode, white in
/// light mode), so everything here reads from it.
class EatStoreHeader extends StatelessWidget {
  const EatStoreHeader({
    super.key,
    required this.menu,
    required this.location,
    required this.colors,
    required this.now,
    this.activeTab,
    this.onJumpToChapter,
    this.onOpenTab,
  });

  final MenuDocument menu;
  final BusinessLocation? location;
  final AzamanColors colors;
  final DateTime now;

  /// The customer's open (or ready-to-pay) table bill at this restaurant.
  final DineInTab? activeTab;
  final ValueChanged<MenuChapter>? onJumpToChapter;
  final ValueChanged<DineInTab>? onOpenTab;

  @override
  Widget build(BuildContext context) {
    final state = EatServingState.of(menu: menu, location: location, now: now);
    final chapters = menu.chapters.where((c) => c.items.isNotEmpty).toList();
    return Column(
      key: const Key('eat-store-header'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          state.headline,
          key: const Key('eat-serving-headline'),
          style: AzText.titleXl.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.6,
          ),
        ),
        if (state.detail != null) ...[
          const SizedBox(height: AzSpace.xxs),
          Text(
            state.detail!,
            key: const Key('eat-serving-detail'),
            style: AzText.body.copyWith(color: colors.textSecondary),
          ),
        ],
        if (chapters.length > 1) ...[
          const SizedBox(height: AzSpace.md),
          SizedBox(
            height: 58,
            child: ListView.separated(
              key: const Key('eat-chapter-rail'),
              scrollDirection: Axis.horizontal,
              itemCount: chapters.length,
              separatorBuilder: (_, __) => const SizedBox(width: AzSpace.sm),
              itemBuilder: (_, i) => _ChapterChip(
                chapter: chapters[i],
                colors: colors,
                onTap: onJumpToChapter == null
                    ? null
                    : () {
                        AzamanHaptics.selection();
                        onJumpToChapter!(chapters[i]);
                      },
              ),
            ),
          ),
        ],
        if (activeTab != null) ...[
          const SizedBox(height: AzSpace.md),
          _TableCard(
            tab: activeTab!,
            colors: colors,
            onOpen: onOpenTab == null ? null : () => onOpenTab!(activeTab!),
          ),
        ],
      ],
    );
  }
}

class _ChapterChip extends StatelessWidget {
  const _ChapterChip({required this.chapter, required this.colors, this.onTap});

  final MenuChapter chapter;
  final AzamanColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final live = chapter.servingNow;
    final soldOut = chapter.soldOutCount;
    final sub = !chapter.hasWindow
        ? '${chapter.items.length} dishes'
        : live
        ? 'until ${chapter.servingUntil}'
        : 'from ${chapter.servingFrom}';
    // The serving section is the filled chip; the rest are outlines, so the
    // eye lands on what can be ordered now.
    final fill = live && chapter.hasWindow
        ? colors.textPrimary
        : Colors.transparent;
    final ink = live && chapter.hasWindow
        ? colors.background
        : colors.textPrimary;
    final subInk = live && chapter.hasWindow
        ? colors.background.withValues(alpha: 0.72)
        : colors.textSecondary;
    return Semantics(
      button: onTap != null,
      label:
          '${chapter.title}, $sub${soldOut > 0 ? ', $soldOut sold out' : ''}',
      child: Material(
        color: fill,
        shape: StadiumBorder(
          side: BorderSide(
            color: live && chapter.hasWindow ? fill : colors.divider,
          ),
        ),
        child: InkWell(
          key: Key('eat-chapter-${chapter.id}'),
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AzSpace.lg,
              vertical: AzSpace.sm,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  chapter.title,
                  style: AzText.label.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  soldOut > 0 ? '$sub · $soldOut sold out' : sub,
                  style: AzText.caption.copyWith(color: subInk),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The customer's table, when the restaurant's staff have opened a bill for
/// them here: where they sit, what the bill stands at, and a way to it.
class _TableCard extends StatelessWidget {
  const _TableCard({required this.tab, required this.colors, this.onOpen});

  final DineInTab tab;
  final AzamanColors colors;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final ready = tab.status.toUpperCase() == 'FINALIZED';
    final where = tab.tableLabel == null || tab.tableLabel!.isEmpty
        ? 'Your table'
        : 'Table ${tab.tableLabel}';
    final total = tab.isGhs
        ? AzMoney.ghs(tab.grandTotal)
        : '${AzMoney.amount(tab.grandTotal)} USDC';
    // A hairline, not a fill: on the white upper panel a card fill would
    // vanish, and the two-tone rule keeps fills for the lower panel.
    return Material(
      key: const Key('eat-table-card'),
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AzRadius.lg),
        side: BorderSide(color: colors.divider),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AzRadius.lg),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AzSpace.md),
          child: Row(
            children: [
              Icon(Icons.table_restaurant_rounded, color: colors.textPrimary),
              const SizedBox(width: AzSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      where,
                      style: AzText.label.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      ready
                          ? 'Your bill is ready · $total'
                          : 'Bill so far · $total',
                      style: AzText.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                ready ? 'Pay' : 'Order more',
                style: AzText.label.copyWith(
                  color: colors.accent,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
