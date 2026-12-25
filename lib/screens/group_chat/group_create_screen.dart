// =============================================================================
// GROUP CREATE SCREEN  (Master Sprint, 2026-05-27)
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_people_picker.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/nav_transitions.dart';

class GroupCreateScreen extends ConsumerStatefulWidget {
  const GroupCreateScreen({super.key});

  @override
  ConsumerState<GroupCreateScreen> createState() => _GroupCreateScreenState();
}

class _GroupCreateScreenState extends ConsumerState<GroupCreateScreen> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  bool _busy = false;
  bool _uploading = false;
  String? _pictureUrl;
  List<GroupPerson> _people = const [];

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Group name required.')));
      return;
    }
    setState(() => _busy = true);
    try {
      final group = await ref
          .read(groupListProvider.notifier)
          .create(
            name: _name.text.trim(),
            description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
            avatarUrl: _pictureUrl,
            initialMemberIds: [for (final p in _people) p.userId],
          );
      if (!mounted) return;
      final navigator = Navigator.of(context)..pop();
      pushWithVerticalTransition(
        navigator.context,
        GroupChatScreen(groupId: group.id),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(plainError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choosePicture() async {
    setState(() => _uploading = true);
    try {
      final url = await ref.read(groupPicturePickerProvider)();
      if (mounted && url != null) setState(() => _pictureUrl = url);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(plainError(e))));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _choosePeople() async {
    final pick = await showGroupPeoplePicker(context, chosen: _people);
    if (mounted && pick != null) setState(() => _people = pick.people);
  }

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    fields: [_name, _desc],
    changed: _pictureUrl != null || _people.isNotEmpty,
    sending: _busy,
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: colors.textPrimary, size: 18),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text(
          'New Group',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: _picture(colors)),
              const SizedBox(height: 18),
              _label(colors, 'Group Name'),
              _input(colors, _name, hint: 'My Trading Crew'),
              const SizedBox(height: 14),
              _label(colors, 'Description (optional)'),
              _input(
                colors,
                _desc,
                hint: 'What is this group about?',
                maxLines: 3,
              ),
              const SizedBox(height: 14),
              _label(colors, 'People'),
              _peopleField(colors),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _busy || _uploading ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.accent,
                    foregroundColor: colors.isDark
                        ? Colors.black
                        : Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    _busy ? 'Creating…' : 'Create Group',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(AzamanColors colors) => Semantics(
    button: true,
    label: _pictureUrl == null
        ? 'Add a group picture'
        : 'Change the group picture',
    excludeSemantics: true,
    child: InkWell(
      key: const ValueKey('group-create-picture'),
      borderRadius: BorderRadius.circular(26),
      onTap: _busy || _uploading ? null : _choosePicture,
      child: SizedBox(
        width: 84,
        height: 84,
        child: _uploading
            ? Center(
                child: CircularProgressIndicator(
                  color: colors.accent,
                  strokeWidth: 2,
                ),
              )
            : _pictureUrl != null
            ? ChatAvatar(imageUrl: _pictureUrl, name: _name.text, size: 84)
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: colors.divider),
                ),
                child: Icon(
                  HugeIconsStroke.camera01,
                  color: colors.textSecondary,
                  size: 26,
                ),
              ),
      ),
    ),
  );

  Widget _peopleField(AzamanColors colors) => InkWell(
    key: const ValueKey('group-create-people'),
    borderRadius: BorderRadius.circular(12),
    onTap: _busy ? null : _choosePeople,
    child: Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.divider),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _people.isEmpty
                  ? 'Choose friends. You can also add people later.'
                  : [for (final p in _people) p.name].join(', '),
              style: TextStyle(
                color: _people.isEmpty
                    ? colors.textTertiary
                    : colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Icon(HugeIconsStroke.userAdd01, color: colors.textPrimary, size: 20),
        ],
      ),
    ),
  );

  Widget _label(AzamanColors colors, String s) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      s.toUpperCase(),
      style: TextStyle(
        color: colors.textTertiary,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
      ),
    ),
  );

  Widget _input(
    AzamanColors colors,
    TextEditingController c, {
    String? hint,
    int maxLines = 1,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.divider),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: TextField(
        controller: c,
        maxLines: maxLines,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          hintText: hint,
          hintStyle: TextStyle(color: colors.textTertiary, fontSize: 13),
        ),
      ),
    );
  }
}
