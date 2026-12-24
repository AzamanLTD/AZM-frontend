import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/widgets/az_state_illustration.dart' show AzStateScene;
import 'package:azaman/widgets/azaman_empty_state.dart';

/// A list that could not be loaded. Never shown for a list that loaded and
/// has nothing in it: that is the page's own empty message.
class LoadFailedState extends StatelessWidget {
  const LoadFailedState({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;

  /// A plain sentence, from `plainError`.
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => AzamanEmptyState(
    icon: HugeIconsStroke.wifiDisconnected01,
    scene: AzStateScene.offline,
    title: title,
    subtitle: message,
    actionLabel: 'Try again',
    onAction: onRetry,
  );
}
