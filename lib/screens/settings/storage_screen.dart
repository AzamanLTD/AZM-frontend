import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/utils/plain_error.dart';

/// What the app keeps on this phone, and a way to give the room back.
class StorageScreen extends ConsumerStatefulWidget {
  const StorageScreen({super.key});

  @override
  ConsumerState<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends ConsumerState<StorageScreen> {
  bool _clearing = false;

  Future<void> _clear() async {
    setState(() => _clearing = true);
    String said;
    try {
      // The room it really freed, measured.
      said = clearedWords(await ref.read(clearSavedPicturesProvider)());
    } catch (e) {
      said = plainError(e, fallback: 'Could not clear the saved pictures.');
    }
    if (!mounted) return;
    setState(() => _clearing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(said), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Storage and data',
    lower: (context, tone, look) => SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          look: look,
          icon: HugeIconsStroke.clean,
          title: 'Clear saved pictures',
          subtitle: 'They load again when you open them. Your chats stay.',
          trailing: SettingsButton(
            look: look,
            label: 'Clear',
            busy: _clearing,
            onTap: _clear,
          ),
        ),
      ],
    ),
  );
}
