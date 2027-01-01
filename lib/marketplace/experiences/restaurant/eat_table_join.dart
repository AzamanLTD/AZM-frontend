// =============================================================================
// EAT TABLE JOIN — sitting down by scanning the table.
//
// A restaurant that allows it puts a code on each table. Scanning it opens
// the customer's own bill at that table (or brings back the one already
// open there), so they can order to the table from the menu.
// =============================================================================

import 'dart:convert';

import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/services/api_client.dart';

/// The table's token from a scanned code: `https://azaman.tech/t/<token>`
/// or `azaman://table/<token>`. Null for anything else.
///
/// Codes made before 24 Dec 2026 carry azaman.app, a domain that is not
/// ours. Only the token is read from them; that address is never opened.
String? eatTableToken(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return null;
  List<String> segments;
  if (uri.scheme == 'azaman' && uri.host == 'table') {
    segments = uri.pathSegments;
  } else if ((isAzamanWebLink(uri) ||
          (uri.scheme == 'https' && uri.host == 'azaman.app')) &&
      uri.pathSegments.length == 2 &&
      uri.pathSegments.first == 't') {
    segments = uri.pathSegments.sublist(1);
  } else {
    return null;
  }
  if (segments.length != 1) return null;
  final token = segments.single;
  return RegExp(r'^[A-Za-z0-9_-]{16,128}$').hasMatch(token) ? token : null;
}

/// A typed number can only recover a table already assigned by staff.
Future<DineInTab> confirmEatSeat(
  ApiClient api,
  String presenceSessionId,
  String label,
) async {
  final res = await api.post('/dine-in/tables/confirm', {
    'presenceSessionId': presenceSessionId,
    'tableLabel': label.trim(),
  });
  final body = jsonDecode(res.body);
  final tab = body is Map ? body['tab'] : null;
  if (tab is! Map) throw const FormatException('Missing table');
  return DineInTab.fromJson(Map<String, dynamic>.from(tab));
}

/// Opens (or rejoins) the customer's bill at the scanned table.
Future<DineInTab> joinTableByToken(
  ApiClient api,
  String token, {
  String? presenceSessionId,
}) async {
  final res = await api.post(
    '/dine-in/tables/${Uri.encodeComponent(token)}/join',
    {if (presenceSessionId != null) 'presenceSessionId': presenceSessionId},
  );
  final body = jsonDecode(res.body);
  final tab = body is Map ? body['tab'] : null;
  if (tab is! Map) {
    throw const FormatException('The table answer had no bill in it.');
  }
  return DineInTab.fromJson(Map<String, dynamic>.from(tab));
}

/// What to tell the customer when the restaurant refuses the table, by the
/// server's reason code; the server's own words otherwise.
String eatTableJoinRefusal(String? code, String serverMessage) {
  switch (code) {
    case 'TABLE_NOT_FOUND':
      return 'That table code is no longer in use. Please ask a waiter.';
    case 'SELF_SERVICE_OFF':
      return 'This restaurant takes table orders through its staff. '
          'Please ask a waiter.';
    case 'TABLE_OCCUPIED':
      return 'Someone is already seated at that table. Please ask a waiter.';
    case 'REMOVED_FROM_TABLE':
      return "The host took you off this table's bill. Please ask a waiter.";
    case 'OPEN_TAB_ELSEWHERE':
      return 'You already have a bill open at another table here.';
    case 'TABLE_UNAVAILABLE':
      return 'That table is not taking orders right now.';
    case 'BUSINESS_PAUSED':
    case 'BUSINESS_SUSPENDED':
    case 'KYB_REQUIRED':
      return 'This restaurant is not taking table orders right now.';
  }
  return serverMessage;
}
