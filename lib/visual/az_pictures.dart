import 'package:flutter/widgets.dart';

/// Says when pictures kept on the GPU have to be drawn again.
///
/// `toImageSync` draws straight into a GPU texture, and the engine does not
/// promise to keep it. In Flutter 3.47.5 with Impeller an Android surface may
/// go without taking the textures with it, because they belong to a context
/// that outlives the surface. But nothing brings one back if the driver drops
/// that context, or if a picture was asked for while there was nothing to draw
/// with: the engine keeps no copy of the drawing and does not try again
/// (display_list_deferred_image_gpu_impeller.cc). The picture would then stay
/// empty for as long as it is kept.
///
/// So every kept picture is drawn again when the app is shown again, and let
/// go when the phone runs low on memory. Listeners are told of both.
class AzPictures extends ChangeNotifier with WidgetsBindingObserver {
  AzPictures._() {
    WidgetsBinding.instance.addObserver(this);
  }

  static final AzPictures instance = AzPictures._();

  bool _away = false;

  /// Goes up each time the pictures made before it may no longer be used.
  int get generation => _generation;
  int _generation = 0;

  void _renew() {
    _generation++;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _away = true;
      case AppLifecycleState.inactive:
      case AppLifecycleState.resumed:
        if (!_away) return;
        _away = false;
        _renew();
    }
  }

  @override
  void didHaveMemoryPressure() => _renew();
}
