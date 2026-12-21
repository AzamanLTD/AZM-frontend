import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';

const _fields = ['Bust or chest', 'Waist', 'Hips', 'Inside leg'];

String? measurementError(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return null;
  final value = double.tryParse(text.replaceAll(',', '.'));
  return RegExp(r'^\d{1,3}([.,]\d{1,2})?$').hasMatch(text) &&
          value != null &&
          value > 0
      ? null
      : 'Use a positive number in cm';
}

final _account = Provider<String?>(
  (ref) => ref.watch(
    authProvider.select(
      (state) => state.isAuthenticated ? state.user?.id : null,
    ),
  ),
);

/// Web previews and demo accounts never retain measurements on disk.
final _session = StateProvider<Map<String, String>>((ref) {
  ref.watch(_account);
  return const {};
});

Future<void> showShopFitNotes(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const _FitSheet(),
    );

class _FitSheet extends ConsumerStatefulWidget {
  const _FitSheet();
  @override
  ConsumerState<_FitSheet> createState() => _FitState();
}

class _FitState extends ConsumerState<_FitSheet> {
  final _form = GlobalKey<FormState>();
  final _controls = {
    for (final key in [..._fields, 'Fit and style'])
      key: TextEditingController(),
  };
  final _storage = const FlutterSecureStorage();
  late final String? _owner;
  late final bool _local;
  String get _key => 'shop_fit_v1_$_owner';
  bool _busy = true;
  String? _error;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _owner = ref.read(_account);
    _local = !kIsWeb && !AppConfig.demoMode && (_owner?.isNotEmpty ?? false);
    _load();
  }

  Future<void> _load() async {
    try {
      final values = _local
          ? jsonDecode(await _storage.read(key: _key) ?? '{}') as Map
          : ref.read(_session);
      if (!mounted || ref.read(_account) != _owner) return;
      for (final e in _controls.entries) {
        e.value.text = values[e.key] as String? ?? '';
      }
      _loaded = true;
      _error = null;
    } catch (_) {
      _error = 'Could not open your notes. Try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save({bool clear = false}) async {
    if (_busy || !_loaded || ref.read(_account) != _owner) return;
    if (!clear && !_form.currentState!.validate()) return;
    final values = <String, String>{
      if (!clear)
        for (final e in _controls.entries)
          if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
    };
    setState(() => _busy = true);
    try {
      if (!_local) {
        ref.read(_session.notifier).state = values;
      } else if (values.isEmpty) {
        await _storage.delete(key: _key);
      } else {
        await _storage.write(key: _key, value: jsonEncode(values));
      }
      if (mounted && ref.read(_account) == _owner) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save changes. Please try again.';
        });
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(_account) != _owner) {
      return const SafeArea(child: Text('Account changed. Reopen your notes.'));
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Form(
          key: _form,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'My fit notes',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 6),
              Text(
                _local
                    ? 'Private to your account on this device. Stores never receive these notes.'
                    : 'For this session only. Stores never receive these notes.',
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_busy) const LinearProgressIndicator(),
              if (!_loaded && !_busy)
                TextButton(onPressed: _load, child: const Text('Retry')),
              if (_loaded) ...[
                for (final key in _controls.keys)
                  TextFormField(
                    enabled: !_busy,
                    controller: _controls[key],
                    maxLength: _fields.contains(key) ? 6 : 100,
                    validator: _fields.contains(key) ? measurementError : null,
                    decoration: InputDecoration(
                      labelText: key,
                      suffixText: _fields.contains(key) ? 'cm' : null,
                      counterText: '',
                    ),
                    keyboardType: _fields.contains(key)
                        ? const TextInputType.numberWithOptions(decimal: true)
                        : TextInputType.text,
                    textInputAction: _fields.contains(key)
                        ? TextInputAction.next
                        : TextInputAction.done,
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: _busy ? null : () => _save(),
                  child: const Text('Save notes'),
                ),
                TextButton(
                  onPressed: _busy ? null : () => _save(clear: true),
                  child: const Text('Clear all notes'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
