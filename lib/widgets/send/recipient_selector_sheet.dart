// =============================================================================
// AZAMAN — RECIPIENT SELECTOR SHEET (unified Send, 2026-10-20)
//
// The focused recipient-selection surface for the shared Send composer.
// One sheet, three honest resolution modes over LIVE backend contracts:
//
//   1. Accepted friends — the authoritative relationship source
//      (friendProvider rows: friendshipId + username + avatar). Any
//      selected friend is send-capable.
//   2. Directory search — /friends/search?q= (username or numeric user
//      id). Hits are cross-matched against the friend rows; results are
//      explicit selections with a Friend / Not connected chip. Not
//      connected ≠ send-capable: the rail is friendship-based and the
//      sheet never silently creates a friendship.
//   3. AZM-ID lookup — /users/lookup/:azamanId (AZM- followed by 9
//      digits, never interpolated raw). The identity contract projects
//      no User.id, so a hit is honestly Not connected.
//
// QR: the scanner runs in pickUsername mode over the SAME audited
// person-identity payload (azaman://user/{username} / @username).
// Reservation check-in codes and dine-in table codes are rejected —
// they are not a payment identity. A scanned username runs the normal
// directory search and requires EXPLICIT selection.
//
// Async honesty: a generation counter drops stale responses (only the
// newest search renders). Self-lookup is blocked instantly client-side
// and typed errors never fake a result.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/favourite_recipients_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/qr_scanner_screen.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/send/send_party.dart' show AzSquircleAvatar;
import 'package:azaman/widgets/az_icon_tap.dart';

/// Opens the recipient selector. Returns the explicitly selected
/// recipient (never a placeholder) or null when dismissed.
Future<SendRecipient?> showRecipientSelectorSheet(
  BuildContext context, {
  SendRecipient? currentRecipient,
  RecipientDiscoveryService? discovery,
  bool openScannerOnShow = false,
  bool requesting = false,
}) {
  return showModalBottomSheet<SendRecipient>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    isDismissible: true,
    enableDrag: true,
    builder: (_) => _RecipientSelectorSheet(
      currentRecipient: currentRecipient,
      requesting: requesting,
      discovery: discovery,
      openScannerOnShow: openScannerOnShow,
    ),
  );
}

/// Opens the same sheet in choose-several mode (Split). Only people who can
/// be asked (accepted friends) are selectable. Returns the chosen people, or
/// null when dismissed without confirming.
Future<List<SendRecipient>?> showMultiRecipientSheet(
  BuildContext context, {
  List<SendRecipient> initial = const [],
  RecipientDiscoveryService? discovery,
}) {
  return showModalBottomSheet<List<SendRecipient>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    isDismissible: true,
    enableDrag: true,
    builder: (_) => _RecipientSelectorSheet(
      discovery: discovery,
      multi: true,
      initialSelection: initial,
    ),
  );
}

class _RecipientSelectorSheet extends ConsumerStatefulWidget {
  const _RecipientSelectorSheet({
    this.currentRecipient,
    this.requesting = false,
    this.discovery,
    this.openScannerOnShow = false,
    this.multi = false,
    this.initialSelection = const [],
  });

  final bool multi;
  final List<SendRecipient> initialSelection;
  final bool requesting;
  final SendRecipient? currentRecipient;
  final RecipientDiscoveryService? discovery;
  final bool openScannerOnShow;

  @override
  ConsumerState<_RecipientSelectorSheet> createState() =>
      _RecipientSelectorSheetState();
}

class _RecipientSelectorSheetState
    extends ConsumerState<_RecipientSelectorSheet> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  Timer? _debounce;

  int _generation = 0;
  bool _searching = false;
  bool _networkFailed = false;
  String? _lookupError;

  List<SendRecipient> _friends = const [];
  List<SendRecipient> _directory = const [];
  SendRecipient? _azmHit;

  // Choose-several mode: the people ticked so far, keyed by username.
  late final Map<String, SendRecipient> _picked = {
    for (final r in widget.initialSelection)
      if (r.username != null) r.username!.toLowerCase(): r,
  };

  late final RecipientDiscoveryService _discovery =
      widget.discovery ?? RecipientDiscoveryService();

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onQueryChanged);
    _seedFriends();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(friendProvider).refreshAll();
      if (mounted && widget.openScannerOnShow) _scanQr();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.removeListener(_onQueryChanged);
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// The friend list is the authoritative friendship source. It is
  /// re-read from the provider on every rebuild so a fresh fetch shows
  /// immediately.
  void _seedFriends() {
    final rows = ref.read(friendProvider).friends;
    final resolved = RecipientDiscoveryService.fromFriendRows(rows);
    if (mounted) setState(() => _friends = resolved);
  }

  void _onQueryChanged() {
    _debounce?.cancel();
    final q = _searchController.text.trim();
    if (q.isEmpty) {
      setState(() {
        _directory = const [];
        _azmHit = null;
        _lookupError = null;
        _networkFailed = false;
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _resolve(q));
  }

  bool _isAzmIdPattern(String q) => RegExp(r'^AZM-\d{9}$').hasMatch(q);

  Future<void> _resolve(String q) async {
    final gen = ++_generation;
    final myAzamanId = ref.read(authProvider).user?.azamanId;
    setState(() {
      _searching = true;
      _lookupError = null;
      _networkFailed = false;
    });

    if (_isAzmIdPattern(q)) {
      final outcome = await _discovery.lookupByAzamanId(
        q,
        myAzamanId: myAzamanId,
      );
      if (gen != _generation) return; // stale response — never render it
      if (!mounted) return;
      setState(() {
        _searching = false;
        _azmHit = null;
        _directory = const [];
        switch (outcome.status) {
          case AzmLookupStatus.found:
            _azmHit = outcome.recipient;
            break;
          case AzmLookupStatus.self:
            _lookupError = "That's your own AZM ID.";
            break;
          case AzmLookupStatus.notFound:
            _lookupError = 'No active account with that AZM ID.';
            break;
          case AzmLookupStatus.malformed:
            _lookupError = 'An AZM ID looks like AZM-123456789.';
            break;
          case AzmLookupStatus.network:
            _networkFailed = true;
            break;
        }
      });
      return;
    }

    // Directory search (username / numeric id) — user text is ALWAYS
    // component-encoded by the service, never interpolated raw.
    final friendRows = ref.read(friendProvider).friends;
    final outcome = await _discovery.searchDirectory(q, friendRows: friendRows);
    if (gen != _generation) return;
    if (!mounted) return;
    setState(() {
      _searching = false;
      _azmHit = null;
      _directory = outcome.results;
      _networkFailed = outcome.networkFailed;
    });
  }

  Future<void> _scanQr() async {
    AzamanHaptics.nav();
    _searchFocus.unfocus();
    final username = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen.pickUsername()),
    );
    if (username == null || !mounted) return;
    _searchController.text = username;
    _resolve(username);
  }

  void _select(SendRecipient r) {
    AzamanHaptics.toggle();
    if (widget.multi) {
      final key = (r.username ?? '').toLowerCase();
      if (key.isEmpty || !r.canReceive) return;
      setState(() {
        if (_picked.remove(key) == null) _picked[key] = r;
      });
      return;
    }
    Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final favourites = ref.watch(favouriteRecipientsProvider);
    final query = _searchController.text.trim();
    final friends = query.isEmpty || _isAzmIdPattern(query)
        ? List<SendRecipient>.of(_friends)
        : _friends
              .where(
                (f) =>
                    (f.username ?? '').toLowerCase().contains(
                      query.toLowerCase(),
                    ) ||
                    (f.displayName?.toLowerCase().contains(
                          query.toLowerCase(),
                        ) ??
                        false),
              )
              .toList();

    // Favourites first everywhere: the rail, and the head of Everyone.
    final favouriteFriends = [
      for (final f in _friends)
        if (f.canReceive &&
            favourites.contains((f.username ?? '').toLowerCase()))
          f,
    ];
    final recentFriends = [
      for (final f in _friends)
        if (f.canReceive &&
            !favourites.contains((f.username ?? '').toLowerCase()))
          f,
    ].take(10).toList();
    friends.sort((a, b) {
      final fa = favourites.contains((a.username ?? '').toLowerCase()) ? 0 : 1;
      final fb = favourites.contains((b.username ?? '').toLowerCase()) ? 0 : 1;
      return fa != fb ? fa - fb : 0;
    });

    return DraggableScrollableSheet(
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10),
                  decoration: BoxDecoration(
                    color: colors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.requesting ? 'Request from' : 'Choose recipient',
                        key: const ValueKey('send-selector-title'),
                        style: AzText.title.copyWith(color: colors.textPrimary),
                      ),
                    ),
                    ScaleTap(
                      key: const ValueKey('send-selector-qr'),
                      onTap: _scanQr,
                      child: Semantics(
                        button: true,
                        label: 'Scan a personal AZAM QR code',
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: ShapeDecoration(
                            color: colors.softSurface,
                            shape: ContinuousRectangleBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                          ),
                          child: Icon(
                            HugeIconsStroke.qrCodeScan,
                            size: 20,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: TextField(
                  key: const ValueKey('send-selector-search'),
                  controller: _searchController,
                  focusNode: _searchFocus,
                  style: TextStyle(color: colors.textPrimary, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Name, @username or AZM ID',
                    hintStyle: TextStyle(color: colors.textTertiary),
                    prefixIcon: Icon(
                      HugeIconsStroke.search01,
                      color: colors.textTertiary,
                      size: 20,
                    ),
                    filled: true,
                    fillColor: colors.softSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 12 + bottomInset),
                  children: [
                    if (query.isEmpty && favouriteFriends.isNotEmpty) ...[
                      _SectionHeader(colors: colors, label: 'Favourites'),
                      _FaceRail(
                        colors: colors,
                        keyPrefix: 'send-selector-fav-',
                        people: favouriteFriends,
                        picked: _picked.keys.toSet(),
                        multi: widget.multi,
                        onPick: _select,
                      ),
                    ],
                    if (query.isEmpty && recentFriends.isNotEmpty) ...[
                      _SectionHeader(colors: colors, label: 'Recent'),
                      _FaceRail(
                        colors: colors,
                        keyPrefix: 'send-selector-recent-',
                        people: recentFriends,
                        picked: _picked.keys.toSet(),
                        multi: widget.multi,
                        onPick: _select,
                      ),
                    ],
                    if (friends.isNotEmpty) ...[
                      _SectionHeader(
                        colors: colors,
                        label: query.isEmpty ? 'Everyone' : 'Friends',
                      ),
                      for (final f in friends)
                        _RecipientRow(
                          colors: colors,
                          recipient: f,
                          starred: favourites.contains(
                            (f.username ?? '').toLowerCase(),
                          ),
                          selected: widget.multi
                              ? _picked.containsKey(
                                  (f.username ?? '').toLowerCase(),
                                )
                              : null,
                          onToggleStar: f.canReceive
                              ? () => ref
                                    .read(favouriteRecipientsProvider.notifier)
                                    .toggle(f.username)
                              : null,
                          onTap: () => _select(f),
                        ),
                    ],
                    if (_azmHit != null) ...[
                      _SectionHeader(colors: colors, label: 'AZM ID match'),
                      _RecipientRow(
                        colors: colors,
                        recipient: _azmHit!,
                        onTap: () => _select(_azmHit!),
                      ),
                    ],
                    if (_directory.isNotEmpty) ...[
                      _SectionHeader(
                        colors: colors,
                        label:
                            'Directory${_directory.length > 1 ? ' (${_directory.length})' : ''}',
                      ),
                      for (final d in _directory)
                        _RecipientRow(
                          colors: colors,
                          recipient: d,
                          onTap: () => _select(d),
                        ),
                    ],
                    if (_searching)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
                    if (_lookupError != null && !_searching)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(
                            _lookupError!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    if (_networkFailed && !_searching)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(
                            'Could not reach the directory. Check your connection and try again.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    if (!_searching &&
                        _lookupError == null &&
                        !_networkFailed &&
                        friends.isEmpty &&
                        _directory.isEmpty &&
                        _azmHit == null &&
                        query.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(
                            'No matches. You can send to accepted friends.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    if (friends.isEmpty && query.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(
                            'No friends yet. Search a username or AZM ID — you can send once you are connected.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.multi)
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 12 + bottomInset),
                  child: ScaleTap(
                    key: const ValueKey('send-selector-done'),
                    onTap: _picked.isEmpty
                        ? null
                        : () => Navigator.of(
                            context,
                          ).pop(_picked.values.toList()),
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _picked.isEmpty
                            ? colors.softSurface
                            : colors.textPrimary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _picked.isEmpty
                            ? 'Pick at least one friend'
                            : 'Done · ${_picked.length}',
                        style: AzText.body.copyWith(
                          fontWeight: FontWeight.w700,
                          color: _picked.isEmpty
                              ? colors.textTertiary
                              : colors.surface,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _FaceRail extends StatelessWidget {
  const _FaceRail({
    required this.colors,
    required this.keyPrefix,
    required this.people,
    required this.onPick,
    required this.picked,
    required this.multi,
  });

  final AzamanColors colors;
  final String keyPrefix;
  final List<SendRecipient> people;
  final ValueChanged<SendRecipient> onPick;
  final Set<String> picked;
  final bool multi;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: people.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final p = people[i];
          final isPicked = picked.contains((p.username ?? '').toLowerCase());
          return ScaleTap(
            key: ValueKey('$keyPrefix${p.username}'),
            onTap: () => onPick(p),
            child: Semantics(
              button: true,
              selected: multi ? isPicked : null,
              label: 'Select ${p.name}',
              excludeSemantics: true,
              child: SizedBox(
                width: 68,
                child: Column(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AzSquircleAvatar(
                          name: p.name,
                          url: p.avatarUrl,
                          size: 64,
                        ),
                        if (multi && isPicked)
                          Positioned(
                            right: -4,
                            bottom: -4,
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colors.textPrimary,
                                border: Border.all(
                                  color: colors.surface,
                                  width: 2,
                                ),
                              ),
                              child: Icon(
                                HugeIconsStroke.tick02,
                                size: 12,
                                color: colors.surface,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      p.name.split(' ').first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyS.copyWith(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.colors, required this.label});
  final AzamanColors colors;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          color: colors.textTertiary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _RecipientRow extends StatelessWidget {
  const _RecipientRow({
    required this.colors,
    required this.recipient,
    required this.onTap,
    this.starred = false,
    this.selected,
    this.onToggleStar,
  });

  final AzamanColors colors;
  final SendRecipient recipient;
  final VoidCallback onTap;
  final bool starred;

  /// Non-null in choose-several mode: whether this row is ticked.
  final bool? selected;
  final VoidCallback? onToggleStar;

  @override
  Widget build(BuildContext context) {
    final r = recipient;
    final url = r.avatarUrl;
    return Semantics(
      button: true,
      label: 'Select ${r.name}${r.canReceive ? '' : ', not connected'}',
      child: ScaleTap(
        onTap: onTap,
        child: Container(
          key: ValueKey('send-selector-row-${r.username}'),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              AzSquircleAvatar(name: r.name, url: url, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.body.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      // Honest identity: AZM ID alone when the backend
                      // returned no username (PR #165 review finding 4).
                      r.identityLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyS.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              // One plain word, no tinted chip: a friend can be paid now,
              // anyone else says why they cannot.
              if (!r.canReceive)
                Text(
                  'Not connected',
                  style: AzText.bodyS.copyWith(
                    color: colors.danger,
                    fontWeight: FontWeight.w700,
                  ),
                )
              else if (selected == null)
                Text(
                  'Friend',
                  style: AzText.bodyS.copyWith(
                    color: colors.textTertiary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              if (selected != null)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(
                    selected!
                        ? HugeIconsSolid.checkmarkCircle02
                        : HugeIconsStroke.circle,
                    size: 24,
                    color: selected! ? colors.textPrimary : colors.textTertiary,
                  ),
                )
              else if (onToggleStar != null)
                AzIconTap(
                  key: ValueKey('send-selector-star-${r.username}'),
                  label: 'Favourite',
                  selected: starred,
                  onTap: onToggleStar,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      starred ? HugeIconsSolid.star : HugeIconsStroke.star,
                      size: 20,
                      color: starred ? colors.textPrimary : colors.textTertiary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
