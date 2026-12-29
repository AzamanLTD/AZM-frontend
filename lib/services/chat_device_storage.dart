import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The iOS plugin includes accessibility in key lookups. Upgrade in place
/// before looking up records under the device-only accessibility class.
class ChatDeviceStorage {
  const ChatDeviceStorage([this._store = const FlutterSecureStorage()]);

  final FlutterSecureStorage _store;
  static const _phone = MethodChannel('azaman/phone');
  static const _options = IOSOptions(
    accountName: 'flutter_secure_storage_service',
    accessibility: KeychainAccessibility.unlocked_this_device,
    synchronizable: false,
  );

  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<bool> _present(String key) async {
    final result = await _phone.invokeMethod<String>('prepareChatKey', key);
    if (result == 'present') return true;
    if (result == 'absent') return false;
    throw StateError('Could not verify chat storage.');
  }

  Future<String?> read({required String key}) async {
    if (!_ios) return _store.read(key: key);
    final present = await _present(key);
    final value = await _store.read(key: key, iOptions: _options);
    if (present && (value == null || value.isEmpty)) {
      // Never turn a locked or unreadable item into an empty outbox or a
      // newly registered device.
      throw StateError('Could not read existing chat storage.');
    }
    return value;
  }

  Future<void> write({required String key, required String value}) async {
    if (!_ios) return _store.write(key: key, value: value);
    // The platform plugin may delete an existing value after a failed
    // update. The native chat writer never performs that fallback.
    final saved = await _phone.invokeMethod<bool>('saveChatKey', {
      'key': key,
      'value': value,
    });
    if (saved != true) throw StateError('Could not save chat storage.');
  }

  Future<void> delete({required String key}) async {
    if (!_ios) return _store.delete(key: key);
    await _present(key);
    await _store.delete(key: key, iOptions: _options);
  }
}
