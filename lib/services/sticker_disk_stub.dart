import 'dart:typed_data';

Future<Uint8List?> read(String key, int length) async => null;
Future<bool> save(String key, Uint8List bytes) async => true;
Future<int?> storedBytes(Iterable<String> keys) async => null;
Future<bool> remove(Iterable<String> keys) async => false;
