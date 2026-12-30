// Local-only Flutter web target. The main app never starts in this window.
import 'dart:convert';
import 'dart:js_interop';

import 'package:azaman/storefront/studio_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

@JS('window')
external _Window get _window;

extension type _Window(JSObject _) implements JSObject {
  external _Window get parent;
  external void addEventListener(String name, JSFunction callback);
  external void postMessage(String data, String origin);
}

extension type _Message(JSObject _) implements JSObject {
  external String get origin;
  external JSObject? get source;
  external JSAny? get data;
}

void main() {
  final uri = Uri.base;
  final session = uri.fragment;
  final parent = _window.parent;
  if (parent == _window ||
      !const {'127.0.0.1', 'localhost'}.contains(uri.host) ||
      !RegExp(r'^[a-f0-9]{32}$').hasMatch(session)) {
    return;
  }
  final current = ValueNotifier<StudioDraft?>(null);
  void notify(String action, [int? revision]) {
    parent.postMessage(
      jsonEncode({
        'type': 'azaman.studio.$action',
        'session': session,
        'canvas': 'azaman-studio-preview-v1',
        'revision': revision,
        if (action == 'ready') 'branchLabel': true,
      }),
      uri.origin,
    );
  }

  WidgetsFlutterBinding.ensureInitialized();
  final report = FlutterError.onError;
  FlutterError.onError = (details) {
    notify('rejected');
    report?.call(details);
  };
  runApp(
    ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: ValueListenableBuilder<StudioDraft?>(
          valueListenable: current,
          builder: (_, draft, _) => draft == null
              ? const SizedBox.shrink()
              : StudioCanvas(draft: draft),
        ),
      ),
    ),
  );
  void receive(_Message event) {
    if (event.origin != uri.origin || event.source != parent) return;
    final data = event.data;
    if (data == null || !data.isA<JSString>()) return;
    try {
      final draft = StudioDraft.read(
        (data as JSString).toDart,
        session,
        current.value?.revision ?? 0,
      );
      if (draft == null) return;
      current.value = draft;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(current.value, draft)) notify('painted', draft.revision);
      });
    } catch (_) {
      notify('rejected');
    }
  }

  _window.addEventListener('message', receive.toJS);
  notify('ready');
}
