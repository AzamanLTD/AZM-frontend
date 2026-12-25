// =============================================================================
// SETTINGS — choices the server keeps and obeys.
//
//   * nothing shows as chosen before the server said so;
//   * saves go one after another, so a late answer never undoes a newer one;
//   * when the answer to a save is lost, the choices are read again, and the
//     page says what is true, or that it does not know;
//   * a server without the route has [Choices.missing]: the rows stay out.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';

/// A choice that did not go through. [sure] is false when neither the save nor
/// the read after it got an answer.
typedef NotSaved = ({Object choice, bool sure});

@immutable
class Choices<T> {
  const Choices({
    this.value,
    this.loading = false,
    this.missing = false,
    this.failed = false,
    this.saving = const {},
    this.notSaved = const {},
  });

  /// The last thing the server said. Null until it has.
  final T? value;
  final bool loading;

  /// This server has no such choices.
  final bool missing;

  /// They could not be read.
  final bool failed;

  /// What is being saved now, by the name of the choice.
  final Map<String, Object> saving;
  final Map<String, NotSaved> notSaved;

  Choices<T> _with({
    T? value,
    bool loading = false,
    bool missing = false,
    bool failed = false,
    Map<String, Object>? saving,
    Map<String, NotSaved>? notSaved,
  }) => Choices(
    value: value ?? this.value,
    loading: loading,
    missing: missing,
    failed: failed,
    saving: saving ?? this.saving,
    notSaved: notSaved ?? this.notSaved,
  );

  /// The words under a switch whose save did not go through.
  String? switchProblem(String key) => switch (notSaved[key]) {
    null => null,
    (choice: final on, sure: true) =>
      'Not saved. It is still ${on == true ? 'off' : 'on'}.',
    _ => maybeNotSaved,
  };

  /// The words under any other choice; [still] is what it was and is.
  String? problem(String key, String still) => switch (notSaved[key]) {
    null => null,
    (choice: _, sure: true) => 'Not saved. It is still $still.',
    _ => maybeNotSaved,
  };

  static const maybeNotSaved = 'No answer, so this may not be saved.';
}

abstract class ServerChoices<T> extends AutoDisposeNotifier<Choices<T>> {
  /// Where they are read and saved.
  String get path;

  T read(Map<String, dynamic> data);

  /// What [value] says about the choice called [key].
  Object? at(T value, String key);

  Future<void> _line = Future.value();

  /// Changes with the person and when nobody looks any more, so an old answer
  /// is never shown and a waiting save is never sent for someone else.
  int _life = 0;

  @override
  Choices<T> build() {
    final person = ref.watch(
      currentUserProvider.select((user) => user.valueOrNull?.id),
    );
    final life = ++_life;
    ref.onDispose(() => _life++);
    _line = Future.value();
    if (person == null) return Choices<T>();
    Future.microtask(() => _load(life));
    return Choices<T>(loading: true);
  }

  Future<void> reload() {
    state = state._with(loading: true);
    return _load(_life);
  }

  Future<void> _load(int life) async {
    if (life != _life) return;
    T? value;
    var failed = false;
    try {
      value = await _ask();
    } catch (e) {
      debugPrint('[Settings] $path could not be read: $e');
      failed = true;
    }
    if (life != _life) return;
    state = state._with(
      value: value,
      failed: failed,
      missing: !failed && value == null,
    );
  }

  /// Null when this server does not have them.
  Future<T?> _ask() async {
    try {
      final res = await ref.read(apiClientProvider).get(path);
      if (res.statusCode == 404) return null;
      return _answer(res);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  T _answer(http.Response res) {
    final body = jsonDecode(res.body);
    if (res.statusCode ~/ 100 != 2 || body is! Map || body['data'] is! Map) {
      throw FormatException('$path answered ${res.statusCode}');
    }
    return read(Map<String, dynamic>.from(body['data'] as Map));
  }

  /// Saves [choice] for [key]; [change] is what the server is sent.
  Future<void> save(String key, Object choice, Map<String, dynamic> change) {
    if (state.saving.containsKey(key)) return _line;
    final life = _life;
    state = state._with(
      saving: {...state.saving, key: choice},
      notSaved: {...state.notSaved}..remove(key),
    );
    return _line = _line.then((_) => _put(life, key, choice, change));
  }

  Future<void> _put(
    int life,
    String key,
    Object choice,
    Map<String, dynamic> change,
  ) async {
    if (life != _life) return;
    T? value;
    var sure = false;
    try {
      value = _answer(await ref.read(apiClientProvider).put(path, change));
    } on ApiException catch (e) {
      debugPrint('[Settings] $path refused $key: $e');
      // Refused is an answer. A server fault is not: it may have been saved.
      sure = e.statusCode >= 400 && e.statusCode < 500;
    } catch (e) {
      debugPrint('[Settings] $path gave no answer for $key: $e');
    }
    if (life != _life) return;
    if (value == null && !sure) {
      try {
        value = await _ask();
        sure = value != null;
      } catch (_) {
        // Not known, and the page says that.
      }
      if (life != _life) return;
    }
    final saved = value != null && at(value, key) == choice;
    state = state._with(
      value: value,
      saving: {...state.saving}..remove(key),
      notSaved: {
        ...state.notSaved,
        if (!saved) key: (choice: choice, sure: sure || value != null),
      },
    );
  }
}
