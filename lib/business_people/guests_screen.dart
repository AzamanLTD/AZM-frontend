// lib/business_people/guests_screen.dart
// =============================================================================
// GUEST BOOK: the people who have had a bill at this restaurant.
//
//   GET /dine-in/guests                 up to 50 of them
//   GET /dine-in/guests/search?query=   up to 10 that match
//
// The server knows a guest's name and Azaman ID here and nothing about how
// often they came or what they spent, so the page does not say it.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/face_row.dart';
import 'package:azaman/business_kit/step_kit.dart' show say;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

typedef Guest = ({String id, String name, String? azamanId});

/// Everybody the server lists, or with [words] those who match.
typedef GuestsOf = ({String business, String words});

final guestsProvider = FutureProvider.autoDispose.family<List<Guest>, GuestsOf>((
  ref,
  of,
) async {
  final api = BusinessApi(ref.watch(apiClientProvider), of.business);
  final body = await api.read(
    of.words.isEmpty
        ? '/dine-in/guests'
        : '/dine-in/guests/search?query=${Uri.encodeQueryComponent(of.words)}',
  );
  if (body['guests'] is! List) {
    throw const FormatException('The guests could not be read.');
  }
  return readList(
    body['guests'],
    (j) => (
      id: readText(j['id']) ?? '',
      name:
          readText(j['displayName']) ??
          readText(j['username']) ??
          'No name yet',
      azamanId: readText(j['azamanId']),
    ),
  );
});

class GuestsScreen extends ConsumerStatefulWidget {
  const GuestsScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<GuestsScreen> createState() => _GuestsScreenState();
}

class _GuestsScreenState extends ConsumerState<GuestsScreen> {
  /// What the server sends at most.
  static const _most = 50;
  static const _shortest = 2;

  String _words = '';
  Timer? _wait;

  GuestsOf get _of => (business: widget.businessId, words: _words);

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _typed(String text) {
    _wait?.cancel();
    final words = text.trim();
    _wait = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() => _words = words.length < _shortest ? '' : words);
      }
    });
  }

  Future<void> _refresh() async {
    ref.invalidate(guestsProvider(_of));
    try {
      await ref.read(guestsProvider(_of).future);
    } catch (_) {
      // The page says it.
    }
  }

  Future<void> _copy(Guest g) async {
    await Clipboard.setData(ClipboardData(text: g.azamanId!));
    if (mounted) say(context, 'The Azaman ID of ${g.name} is copied.');
  }

  @override
  Widget build(BuildContext context) {
    final guests = ref.watch(guestsProvider(_of));
    return SettingsPage(
      title: 'Guest book',
      scrollKey: const PageStorageKey('business-guests'),
      onRefresh: _refresh,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('guests-search'),
            onChanged: _typed,
            style: TextStyle(color: look.ink, fontSize: 16),
            cursorColor: look.ink,
            decoration: InputDecoration(
              hintText: 'Name or Azaman ID',
              hintStyle: TextStyle(color: look.quietInk),
              prefixIcon: Icon(
                HugeIconsStroke.search01,
                color: look.quietInk,
                size: 20,
              ),
              filled: true,
              fillColor: tone.lowerCard,
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(24)),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          guests.when(
            skipLoadingOnRefresh: true,
            skipError: true,
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: AzTurning(size: 26)),
            ),
            error: (e, _) => SettingsProblem(
              tone: tone,
              text: plainError(e),
              onRetry: _refresh,
            ),
            data: (all) => _list(tone, look, all),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _list(AzTwoTone tone, SettingsLook look, List<Guest> all) {
    if (all.isEmpty) {
      return SettingsNote(
        _words.isEmpty
            ? 'Nobody yet. A guest with Azaman is here after their first bill.'
            : 'No guest here has that name or ID.',
        look: look,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          tone: tone,
          children: [
            for (final g in all)
              FaceRow(
                key: ValueKey('guest-${g.id}'),
                look: look,
                name: g.name,
                detail: g.azamanId,
                trailing: g.azamanId == null ? null : HugeIconsStroke.copy01,
                onTap: g.azamanId == null ? null : () => _copy(g),
              ),
          ],
        ),
        if (_words.isEmpty && all.length >= _most)
          SettingsNote(
            'These are $_most of your guests. Search finds the others.',
            look: look,
          ),
      ],
    );
  }
}
