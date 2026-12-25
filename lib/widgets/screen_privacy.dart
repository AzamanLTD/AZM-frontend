// Keeps a page out of screenshots and out of the picture the phone keeps of the
// app when it is left. For what would harm somebody if a stranger scrolled past
// it: identity details and backup codes.
//
// Android blocks screenshots while such a page is open; an iPhone cannot, so
// there the page is covered when the app is left.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class PrivateScreen extends StatefulWidget {
  const PrivateScreen({super.key, required this.child});

  final Widget child;

  @visibleForTesting
  static const channel = MethodChannel('azaman/phone');

  static int _open = 0;
  static bool _told = false;

  static void _count(int change) {
    _open += change;
    // One page closing as the next opens must not lift the cover in between.
    scheduleMicrotask(() async {
      final private = _open > 0;
      if (private == _told) return;
      _told = private;
      try {
        await channel.invokeMethod<void>('privateScreen', private);
      } on MissingPluginException {
        // The web and the tests have no cover.
      } on PlatformException catch (e) {
        debugPrint('[PrivateScreen] $e');
      }
    });
  }

  @override
  State<PrivateScreen> createState() => _PrivateScreenState();
}

class _PrivateScreenState extends State<PrivateScreen> {
  @override
  void initState() {
    super.initState();
    PrivateScreen._count(1);
  }

  @override
  void dispose() {
    PrivateScreen._count(-1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
