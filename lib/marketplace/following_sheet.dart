// lib/marketplace/following_sheet.dart
// =============================================================================
// WHAT "FOLLOWING" OPENS on a shop's page: whether its news comes to the
// person, and to stop following. Somebody tired of the news does not have to
// leave the shop.
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Leaves with true when the person wants to stop following. [onNews] hears
/// every answer the server took.
Future<bool?> showFollowing(
  BuildContext context, {
  required String businessId,
  required String name,
  required bool news,
  required ValueChanged<bool> onNews,
}) => AzamanSheet.showWhisper<bool>(
  context,
  builder: (_) => _Following(
    businessId: businessId,
    name: name,
    news: news,
    onNews: onNews,
  ),
);

class _Following extends ConsumerStatefulWidget {
  const _Following({
    required this.businessId,
    required this.name,
    required this.news,
    required this.onNews,
  });

  final String businessId;
  final String name;
  final bool news;
  final ValueChanged<bool> onNews;

  @override
  ConsumerState<_Following> createState() => _FollowingState();
}

class _FollowingState extends ConsumerState<_Following> {
  late bool _news = widget.news;
  bool _saving = false;
  String? _problem;

  Future<void> _want(bool wanted) async {
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      final response = await ref.read(apiClientProvider).put(
        '/follows/${Uri.encodeComponent(widget.businessId)}/news',
        {'wanted': wanted},
      );
      final result = jsonDecode(response.body) as Map<String, dynamic>;
      if (result['success'] != true ||
          (result.containsKey('news') && result['news'] != wanted)) {
        throw const FormatException('Could not confirm your news preference.');
      }
      widget.onNews(wanted);
      if (mounted) setState(() => _news = wanted);
    } catch (e) {
      if (mounted) setState(() => _problem = plainError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    final colors = ref.watch(themeProvider).colors;
    final look = SettingsLook.of(tone);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'You follow ${widget.name}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Material(
            color: tone.lowerCard,
            shape: settingsShape(24),
            clipBehavior: Clip.antiAlias,
            child: SettingsSwitchRow(
              key: const ValueKey('following-news'),
              look: look,
              tone: tone,
              icon: HugeIconsStroke.megaphone01,
              title: 'News from this shop',
              subtitle: _news
                  ? 'You hear what is new here'
                  : 'You follow it without its news',
              value: _news,
              saving: _saving,
              problem: _problem,
              onChanged: _want,
            ),
          ),
          const SizedBox(height: 12),
          SettingsButton(
            key: const ValueKey('following-stop'),
            look: look,
            label: 'Stop following',
            fill: colors.textPrimary.withValues(alpha: 0.08),
            ink: colors.textPrimary,
            onTap: _saving ? null : () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
  }
}
