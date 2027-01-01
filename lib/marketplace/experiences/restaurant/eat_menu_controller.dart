// =============================================================================
// EAT MENU CONTROLLER — keeps the pinned section rail and the page in step.
//
// The rail lights the section under it as the page scrolls, and a tap on a
// rail chip scrolls that section up to sit just under the pinned bars.
// =============================================================================

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

class EatMenuController extends ChangeNotifier {
  EatMenuController({ScrollController? scrollController})
    : scrollController = scrollController ?? ScrollController() {
    this.scrollController.addListener(_spy);
  }

  /// The store page's scroll controller (the frame scrolls with it).
  final ScrollController scrollController;

  final Map<String, GlobalKey> _keys = {};
  List<String> _order = const [];

  /// The height of everything pinned above the sections (the store's bar
  /// and the rail), so a jump lands a section just under them.
  double pinnedExtent = 0;

  String? _active;
  String? get activeSectionId => _active;

  GlobalKey keyFor(String sectionId) =>
      _keys.putIfAbsent(sectionId, () => GlobalKey(debugLabel: sectionId));

  /// The sections in page order. Called when the menu is (re)built.
  void setSections(List<String> ids) {
    _order = List.unmodifiable(ids);
    _keys.removeWhere((id, _) => !ids.contains(id));
    if (_active == null || !ids.contains(_active)) {
      _active = ids.isEmpty ? null : ids.first;
    }
  }

  bool _measureQueued = false;

  /// Scroll listeners run before the new layout, so the sections are
  /// measured once the frame has been laid out.
  void _spy() {
    if (_measureQueued) return;
    _measureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureQueued = false;
      if (_disposed) return;
      _measure();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _disposed = false;
  int _jumpRevision = 0;
  bool _jumping = false;
  String? _endSelection;

  void _measure() {
    if (_order.isEmpty || _jumping) return;
    // Several short sections can share the same final scroll offset.
    if (_endSelection != null &&
        _active == _endSelection &&
        scrollController.hasClients &&
        scrollController.position.extentAfter < 1) {
      return;
    }
    _endSelection = null;
    String? current;
    for (final id in _order) {
      final top = _topOf(id);
      if (top == null) continue;
      if (top <= pinnedExtent + 24) current = id;
    }
    current ??= _order.first;
    if (current != _active) {
      _active = current;
      notifyListeners();
    }
  }

  /// The section's top edge on screen, or null when it isn't laid out.
  double? _topOf(String id) {
    final box = _keys[id]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero).dy;
  }

  Future<void> jumpTo(String id, {bool animate = true}) async {
    final box = _keys[id]?.currentContext?.findRenderObject();
    if (box == null || !scrollController.hasClients) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final reveal = viewport.getOffsetToReveal(box, 0).offset;
    final position = scrollController.position;
    // The viewport already accounts for both pinned slivers.
    final target = reveal.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final revision = ++_jumpRevision;
    _jumping = true;
    _endSelection = target == position.maxScrollExtent ? id : null;
    _active = id;
    notifyListeners();
    try {
      if (!animate) {
        scrollController.jumpTo(target);
        return;
      }
      await scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    } finally {
      if (!_disposed && revision == _jumpRevision) {
        _jumping = false;
        _spy();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    scrollController.removeListener(_spy);
    scrollController.dispose();
    super.dispose();
  }
}
