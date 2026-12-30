import 'dart:convert';

import 'package:azaman/work/shop/stock_transfer_data.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class TransferStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _DeviceStorage implements TransferStorage {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
      synchronizable: false,
    ),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

// Web and unsupported desktops keep only the existing in-memory retry.
final transferStorageProvider = Provider<TransferStorage?>((ref) {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS)) {
    return null;
  }
  return _DeviceStorage();
});

typedef TransferScope = ({
  String user,
  String profile,
  String store,
  String? branch,
});

final transferRecoveryProvider =
    Provider.family<TransferRecovery, TransferScope>(
      (ref, scope) =>
          TransferRecovery(ref.watch(transferStorageProvider), scope),
    );

/// One secure record per signed-in worker and workplace selection. Changes
/// are serialized so a late reply cannot overwrite another pending request.
class TransferRecovery {
  TransferRecovery(this._storage, this._scope);
  final TransferStorage? _storage;
  final TransferScope _scope;
  late final _scopeId = sha256
      .convert(
        utf8.encode(
          jsonEncode([
            _scope.user,
            _scope.store,
            _scope.profile,
            _scope.branch,
          ]),
        ),
      )
      .toString();
  late final _key = 'shop.transfer.v1.$_scopeId';
  final _records = <String, TransferJson>{};
  final _finished = <String>{};
  bool _loaded = false;
  Future<void> _tail = Future.value();

  Future<void> _serial(Future<void> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.catchError((Object _) {});
    return result;
  }

  Future<void> load() => _serial(() async {
    if (_loaded) return;
    final raw = await _storage?.read(_key);
    if (raw != null) {
      final data = jsonDecode(raw);
      if (data is! TransferJson ||
          data['scope'] != _key ||
          data['pending'] is! List) {
        throw const FormatException('Check saved transfers.');
      }
      final records = <String, TransferJson>{};
      for (final item in data['pending'] as List) {
        if (item is! TransferJson ||
            item['requestId'] is! String ||
            records.containsKey(item['requestId'])) {
          throw const FormatException('Check saved transfers.');
        }
        records[item['requestId'] as String] = item;
      }
      _records.addAll(records);
    }
    _loaded = true;
  });

  TransferOrder? visible(TransferBoard board) {
    for (final record in _records.values) {
      final order = TransferOrder.restore(record, board, _scope.branch);
      if (order != null) return order;
    }
    return null;
  }

  Future<void> _save(Map<String, TransferJson> records) async {
    final storage = _storage;
    if (storage == null) return;
    final value = jsonEncode({
      'scope': _key,
      'pending': records.values.toList(),
    });
    await storage.write(_key, value);
    if (await storage.read(_key) != value) {
      throw const FormatException('Could not verify saved transfers.');
    }
  }

  Future<void> prepare(TransferOrder order) => _serial(() async {
    final id = order.requestId;
    if (!_loaded || _finished.contains(id)) {
      throw const FormatException('Reopen the transfer.');
    }
    final record = order.recoveryRecord;
    final old = _records[id];
    if (old != null && !mapEquals(old, record)) {
      throw const FormatException('Check the transfer again.');
    }
    await _save({..._records, id: record});
    _records[id] = record;
  });

  Future<void> retire(TransferOrder order) => _serial(() async {
    _finished.add(order.requestId);
    _records.remove(order.requestId);
    if (_records.isEmpty) {
      try {
        await _storage?.delete(_key);
        if (await _storage?.read(_key) == null) return;
      } catch (_) {
        // An empty journal is a second way to retire the last request.
      }
    }
    await _save(_records);
  });
}
