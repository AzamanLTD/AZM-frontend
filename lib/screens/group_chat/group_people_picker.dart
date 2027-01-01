// =============================================================================
// CHOOSING PEOPLE FOR A GROUP
//
// Friends by name, several at once. Someone who is not a friend can be added
// by typing their phone number, where that is offered.
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/az_loading.dart';

/// Picks a picture and uploads it. Null when none was chosen.
Future<String?> pickGroupPicture() async {
  final picked = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    imageQuality: 80,
    maxWidth: 1024,
  );
  if (picked == null) return null;
  final sent = await ChatMediaService.instance.uploadImage(File(picked.path));
  return sent.url;
}

/// How a group's picture is chosen; a test gives its own.
final groupPicturePickerProvider = Provider<Future<String?> Function()>(
  (ref) => pickGroupPicture,
);

class GroupPerson {
  const GroupPerson({required this.userId, required this.name, this.imageUrl});

  final int userId;
  final String name;
  final String? imageUrl;
}

/// Friends to add, or one phone number.
typedef GroupPick = ({List<GroupPerson> people, String? phone});

/// Every accepted friend: the server pages this list.
Future<List<GroupPerson>> loadGroupFriends() async {
  final found = <int, GroupPerson>{};
  final cursors = <String>{};
  String? cursor;
  do {
    final query = Uri(
      queryParameters: {'limit': '100', 'cursor': ?cursor},
    ).query;
    final body = jsonDecode((await apiClient.get('/friends?$query')).body);
    if (body is! Map) break;
    for (final row in body['friends'] as List? ?? const []) {
      if (row is! Map || row['friend'] is! Map) continue;
      // Someone this member blocked cannot be put in a group with them.
      if (row['blockedByMe'] == true) continue;
      final person = row['friend'] as Map;
      final id = int.tryParse('${person['id']}');
      if (id == null || id <= 0) continue;
      final nickname = row['nickname'] is String
          ? (row['nickname'] as String).trim()
          : '';
      found[id] = GroupPerson(
        userId: id,
        name: nickname.isNotEmpty
            ? nickname
            : (person['displayName'] ?? person['username'] ?? '—').toString(),
        imageUrl: person['profilePictureUrl']?.toString(),
      );
    }
    cursor = body['hasMore'] == true ? body['nextCursor']?.toString() : null;
    // A repeated cursor would page forever.
  } while (cursor != null && cursors.add(cursor));
  return found.values.toList();
}

/// Opens the picker. [exclude] are people who are in the group already;
/// [chosen] start ticked. Null when it was closed without choosing.
Future<GroupPick?> showGroupPeoplePicker(
  BuildContext context, {
  Set<int> exclude = const {},
  List<GroupPerson> chosen = const [],
  bool allowPhone = false,
}) => AzamanSheet.showPanel<GroupPick>(
  context,
  initialFraction: AzSheetGeometry.panelExtendedFraction,
  builder: (_, scroll) => _GroupPeoplePicker(
    exclude: exclude,
    chosen: chosen,
    allowPhone: allowPhone,
    scrollController: scroll,
  ),
);

class _GroupPeoplePicker extends ConsumerStatefulWidget {
  const _GroupPeoplePicker({
    required this.exclude,
    required this.chosen,
    required this.allowPhone,
    required this.scrollController,
  });

  final Set<int> exclude;
  final List<GroupPerson> chosen;
  final bool allowPhone;
  final ScrollController scrollController;

  @override
  ConsumerState<_GroupPeoplePicker> createState() => _GroupPeoplePickerState();
}

class _GroupPeoplePickerState extends ConsumerState<_GroupPeoplePicker> {
  /// Null while loading.
  List<GroupPerson>? _friends;
  bool _failed = false;
  String _query = '';
  late final Map<int, GroupPerson> _chosen = {
    for (final p in widget.chosen) p.userId: p,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _friends = null;
      _failed = false;
    });
    try {
      final all = await loadGroupFriends();
      if (!mounted) return;
      setState(
        () => _friends = [
          for (final p in all)
            if (!widget.exclude.contains(p.userId)) p,
        ],
      );
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// What is typed, when it can be a phone number.
  String? get _phone {
    if (!widget.allowPhone) return null;
    final typed = _query.trim();
    if (!RegExp(r'^\+?[\d\s\-()]+$').hasMatch(typed)) return null;
    return typed.replaceAll(RegExp(r'\D'), '').length >= 9 ? typed : null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final query = _query.trim().toLowerCase();
    final phone = _phone;
    final selected = _chosen.values.toList(growable: false);
    final shown = [
      for (final p in _friends ?? const <GroupPerson>[])
        if (p.name.toLowerCase().contains(query)) p,
    ];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              controller: widget.scrollController,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                  sliver: SliverList.list(
                    children: [
                      Text(
                        'Add people',
                        style: AzText.titleL.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AzSpace.md),
                      TextField(
                        key: const ValueKey('group-people-search'),
                        onChanged: (v) => setState(() => _query = v),
                        style: AzText.body.copyWith(color: colors.textPrimary),
                        decoration: InputDecoration(
                          hintText: widget.allowPhone
                              ? 'Search friends or type a phone number'
                              : 'Search friends',
                          hintStyle: AzText.body.copyWith(
                            color: colors.textTertiary,
                          ),
                          prefixIcon: Icon(
                            HugeIconsStroke.search01,
                            color: colors.textSecondary,
                          ),
                          filled: true,
                          fillColor: colors.softSurface,
                          border: const OutlineInputBorder(
                            borderRadius: AzRadius.brLg,
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: AzSpace.sm),
                      if (_chosen.isNotEmpty)
                        SizedBox(
                          height:
                              24 +
                              MediaQuery.textScalerOf(
                                context,
                              ).scale(14).clamp(24, double.infinity),
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: selected.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (_, i) {
                              final person = selected[i];
                              return TextButton.icon(
                                key: ValueKey('group-unpick-${person.userId}'),
                                onPressed: () => setState(
                                  () => _chosen.remove(person.userId),
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: colors.textPrimary,
                                  backgroundColor: colors.softSurface,
                                  minimumSize: const Size(48, 48),
                                ),
                                icon: AzAvatar(
                                  name: person.name,
                                  imageUrl: person.imageUrl,
                                  size: 24,
                                ),
                                label: Semantics(
                                  label: 'Remove ${person.name}',
                                  excludeSemantics: true,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 152,
                                        ),
                                        child: personLabel(
                                          person.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: colors.textPrimary,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Icon(
                                        HugeIconsStroke.cancel01,
                                        size: 16,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      if (phone != null)
                        ListTile(
                          key: const ValueKey('group-people-phone'),
                          minTileHeight: 56,
                          leading: Icon(
                            HugeIconsStroke.call,
                            color: colors.textPrimary,
                          ),
                          title: Text(
                            'Add $phone',
                            style: AzText.bodyL.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          onTap: () => Navigator.pop<GroupPick>(context, (
                            people: const [],
                            phone: phone,
                          )),
                        ),
                      if (_failed)
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                "Couldn't load your friends.",
                                style: AzText.body.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: colors.textPrimary,
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: _load,
                              child: const Text('Try again'),
                            ),
                          ],
                        )
                      else if (_friends == null)
                        const AzLoadingRows()
                      else if (shown.isEmpty && phone == null)
                        Padding(
                          padding: const EdgeInsets.all(AzSpace.xxl),
                          child: Text(
                            query.isNotEmpty
                                ? 'No friend matches your search.'
                                : 'No friends to add.',
                            textAlign: TextAlign.center,
                            style: AzText.body.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SliverList.builder(
                  itemCount: shown.length,
                  itemBuilder: (_, i) {
                    final person = shown[i];
                    return CheckboxListTile(
                      key: ValueKey('group-person-${person.userId}'),
                      value: _chosen.containsKey(person.userId),
                      activeColor: colors.accent,
                      secondary: AzAvatar(
                        imageUrl: person.imageUrl,
                        name: person.name,
                        size: 44,
                      ),
                      title: personLabel(
                        person.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.bodyL.copyWith(color: colors.textPrimary),
                      ),
                      onChanged: (on) => setState(() {
                        if (on == true) {
                          _chosen[person.userId] = person;
                        } else {
                          _chosen.remove(person.userId);
                        }
                      }),
                    );
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AzSpace.lg),
            child: FilledButton(
              key: const ValueKey('group-people-done'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: colors.textPrimary,
                foregroundColor: colors.background,
              ),
              onPressed: _chosen.isEmpty && widget.chosen.isEmpty
                  ? null
                  : () => Navigator.pop<GroupPick>(context, (
                      people: _chosen.values.toList(),
                      phone: null,
                    )),
              child: Text(switch (_chosen.length) {
                0 => 'Done',
                1 => 'Add 1 person',
                final n => 'Add $n people',
              }),
            ),
          ),
        ],
      ),
    );
  }
}
