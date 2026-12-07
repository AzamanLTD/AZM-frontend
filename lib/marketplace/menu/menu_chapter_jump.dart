import 'package:flutter/widgets.dart';

/// Carries "open the menu at this chapter" from a restaurant's store header
/// down to its menu book, which sits several widgets below.
///
/// The header calls [MenuChapterJump.of]`(context).request(id)`; the book
/// listens and jumps once per request (the same chapter can be asked for
/// twice, so each request is a fresh value).
class MenuChapterJumpController extends ValueNotifier<String?> {
  MenuChapterJumpController() : super(null);

  void request(String chapterId) {
    // Clearing first makes a repeat request for the same chapter fire again.
    value = null;
    value = chapterId;
  }
}

class MenuChapterJump extends InheritedWidget {
  const MenuChapterJump({
    super.key,
    required this.controller,
    required super.child,
  });

  final MenuChapterJumpController controller;

  static MenuChapterJumpController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MenuChapterJump>()?.controller;

  @override
  bool updateShouldNotify(MenuChapterJump oldWidget) =>
      oldWidget.controller != controller;
}
