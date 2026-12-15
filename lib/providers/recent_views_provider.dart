// lib/providers/recent_views_provider.dart
// =============================================================================
// Recently viewed places — a small local list for Home.
//
// When a member opens a restaurant, store, stay or operator page, one entry
// is written here: who it was, which of the five worlds it belongs to, and
// when. Home reads the list back as "Recently viewed". Nothing is invented:
// an entry exists only because the member opened that page on this phone.
//
// Stored on the phone only (SharedPreferences, one JSON list). Newest first,
// one entry per business, capped. It never leaves the device.
// =============================================================================
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kKey = 'recent_views_v1';

/// The most places kept.
const int kRecentViewsCap = 12;

@immutable
class RecentView {
  const RecentView({
    required this.bizId,
    required this.name,
    required this.category,
    required this.viewedAt,
    this.logoUrl,
  });

  /// The business's public id (`BIZ-…`): what the profile route opens.
  final String bizId;
  final String name;

  /// The business category wire (`FOOD_BEVERAGE`, `RETAIL`, `HOSPITALITY`,
  /// `LOGISTICS`, …). Decides which world's colour and icon Home shows.
  final String category;
  final DateTime viewedAt;
  final String? logoUrl;

  Map<String, dynamic> toJson() => {
    'bizId': bizId,
    'name': name,
    'category': category,
    'viewedAt': viewedAt.toIso8601String(),
    if (logoUrl != null) 'logoUrl': logoUrl,
  };

  static RecentView? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final bizId = raw['bizId']?.toString() ?? '';
    final name = raw['name']?.toString() ?? '';
    final at = DateTime.tryParse(raw['viewedAt']?.toString() ?? '');
    if (bizId.isEmpty || name.isEmpty || at == null) return null;
    final logo = raw['logoUrl']?.toString();
    return RecentView(
      bizId: bizId,
      name: name,
      category: raw['category']?.toString() ?? '',
      viewedAt: at,
      logoUrl: (logo == null || logo.isEmpty) ? null : logo,
    );
  }
}

class RecentViewsNotifier extends StateNotifier<List<RecentView>> {
  RecentViewsNotifier({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      super(const []) {
    _load();
  }

  final DateTime Function() _clock;
  bool _touched = false;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kKey);
    if (raw == null || !mounted) return;
    try {
      final stored = (jsonDecode(raw) as List)
          .map(RecentView.tryParse)
          .whereType<RecentView>()
          .toList();
      if (_touched) {
        // Something was opened while the list was loading: keep it first.
        final ids = state.map((v) => v.bizId).toSet();
        state = [
          ...state,
          ...stored.where((v) => !ids.contains(v.bizId)),
        ].take(kRecentViewsCap).toList();
      } else {
        state = stored.take(kRecentViewsCap).toList();
      }
    } catch (_) {
      // A damaged list is dropped, never shown half-read.
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kKey,
      jsonEncode(state.map((v) => v.toJson()).toList()),
    );
  }

  /// Writes the page the member just opened to the front of the list.
  Future<void> record({
    required String bizId,
    required String name,
    required String category,
    String? logoUrl,
  }) async {
    if (bizId.isEmpty || name.trim().isEmpty) return;
    _touched = true;
    final entry = RecentView(
      bizId: bizId,
      name: name.trim(),
      category: category,
      logoUrl: (logoUrl == null || logoUrl.isEmpty) ? null : logoUrl,
      viewedAt: _clock(),
    );
    state = [
      entry,
      ...state.where((v) => v.bizId != bizId),
    ].take(kRecentViewsCap).toList();
    await _persist();
  }

  Future<void> clear() async {
    state = const [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kKey);
  }
}

final recentViewsProvider =
    StateNotifierProvider<RecentViewsNotifier, List<RecentView>>(
      (_) => RecentViewsNotifier(),
    );
