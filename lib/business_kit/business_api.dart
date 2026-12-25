// lib/business_kit/business_api.dart
// =============================================================================
// ASKING THE SERVER FOR ONE BUSINESS. Every page where a business runs itself
// says which business it is for, takes only an answer the server confirmed, and
// sends a picture the same way. The small readers below take what a row holds
// without ever making something up: unknown stays null.
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:azaman/business_kit/step_kit.dart' show twoPlaces;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/utils/az_money.dart';

typedef Json = Map<String, dynamic>;

Json readMap(Object? v) => v is Map ? v.cast<String, dynamic>() : const {};

String? readText(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

int? readInt(Object? v) =>
    v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');

List<String> readTexts(Object? v) => [
  for (final one in v is List ? v : const []) ?readText(one),
];

List<T> readList<T>(Object? v, T Function(Json) make) => [
  for (final row in v is List ? v : const [])
    if (row is Map) make(row.cast<String, dynamic>()),
];

/// An amount as text with two decimals, or null when there is none.
String? readCedis(Object? v) => twoPlaces(readText(v));

/// An amount as the server wrote it, which here may stand below zero: more can
/// be taken back in a day than was sold.
String? readSigned(Object? v) {
  final text = readText(v);
  if (text == null || !text.startsWith('-')) return readCedis(text);
  final below = readCedis(text.substring(1));
  return below == null ? null : '-$below';
}

/// "450.00" as 45000, to compare without rounding. Null when not known.
int? pesewasOf(String? amount) {
  final m = RegExp(r'^(-?)(\d+)\.(\d\d)$').firstMatch(amount ?? '');
  if (m == null) return null;
  final all = int.parse('${m[2]}${m[3]}');
  return m[1] == '-' ? -all : all;
}

/// 45000 as "450.00".
String fromPesewas(int pesewas) {
  final p = pesewas.abs();
  return '${pesewas < 0 ? '-' : ''}${p ~/ 100}.${(p % 100).toString().padLeft(2, '0')}';
}

/// A moment, on this phone's clock.
DateTime? readTime(Object? v) => DateTime.tryParse('${v ?? ''}')?.toLocal();

/// "GH₵ 450.00", or a dash when it is not known.
String cedis(String? amount) => AzMoney.ghsExact(twoPlaces(amount)) ?? '—';

/// The same for an amount that may stand below zero: the minus comes first.
String signedCedis(String? amount) => amount != null && amount.startsWith('-')
    ? '−${cedis(amount.substring(1))}'
    : cedis(amount);

/// Safe inside an address.
String inPath(String id) => Uri.encodeComponent(id);

class BusinessApi {
  BusinessApi(this.client, this.businessId, {BusinessService? upload})
    : headers = workplaceHeaders(businessId),
      _upload = upload;

  final ApiClient client;

  /// Null lets the server choose, for somebody with one job.
  final String? businessId;
  final Map<String, String>? headers;
  final BusinessService? _upload;

  /// The answer, only when the server says it happened.
  Json confirmed(dynamic res) {
    final body = readMap(jsonDecode(res.body));
    final said =
        body['success'] == true ||
        (body['success'] == null &&
            (body.containsKey('data') || body['ok'] == true));
    if (!said) throw const FormatException('The server did not confirm this.');
    return body;
  }

  Future<Json> read(String path) async =>
      confirmed(await client.get(path, headers: headers));

  /// [once] is the same for every try of one thing, so the server does it once.
  Future<Json> post(String path, [Json body = const {}, String? once]) async =>
      confirmed(
        await client.post(path, body, headers: headers, idempotencyKey: once),
      );

  Future<Json> patch(String path, Json body) async =>
      confirmed(await client.patch(path, body: body, headers: headers));

  Future<Json> put(String path, Json body) async =>
      confirmed(await client.put(path, body, headers: headers));

  Future<void> remove(String path) => client.delete(path, headers: headers);

  Future<String> picture(File file, {required String folder}) =>
      (_upload ?? BusinessService()).uploadBusinessImage(
        file,
        folder: folder,
        headers: headers,
      );
}
