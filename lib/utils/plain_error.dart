import 'dart:async' show TimeoutException;
import 'dart:io' show HttpException, SocketException, TlsException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/second_factor_gate.dart';

/// What a person reads when something fails.
///
/// The server's own sentence when it refused the request and wrote one; a
/// plain sentence for no connection, a server fault or an ended session; else
/// [fallback]. Status codes, exception names and raw replies go to the log
/// only. [error] may also be text a provider kept from an earlier error.
///
/// Not for an action that moves money and may still have gone through: use
/// `moneyOutFailureText`, which never calls an open outcome a failure.
String plainError(
  Object? error, {
  String fallback = 'Something went wrong. Try again.',
}) {
  final text = _plain(error);
  if (text != null) return text;
  debugPrint('[Error] $error');
  return fallback;
}

/// The sentence for no connection, on its own.
const noConnectionText = 'No connection. Check your internet and try again.';
const serverFaultText = 'Azaman is having a problem. Try again in a moment.';

String? _plain(Object? error) {
  switch (error) {
    case null:
      return null;
    case SecondFactorStop():
      return error.message;
    case TimeoutException() ||
        SocketException() ||
        HttpException() ||
        TlsException() ||
        http.ClientException():
      debugPrint('[Error] $error');
      return noConnectionText;
    case ApiException():
      if (error.statusCode >= 500) {
        debugPrint('[Error] ${error.statusCode} $error');
        return serverFaultText;
      }
      if (error.statusCode == 401 &&
          const {'TOKEN_EXPIRED', 'TOKEN_STALE'}.contains(error.code)) {
        return 'Sign in again to go on.';
      }
      return _sentence('$error');
    // A fault in the app itself (a wrong type, a null) has no words for people.
    case Error():
      return null;
    default:
      return _sentence('$error');
  }
}

final _name = RegExp(r'^(?:_?[A-Z]\w*(?:Exception|Error)|Exception|Error): *');
final _network = RegExp(
  r'SocketException|ClientException|TimeoutException|HandshakeException|'
  'Failed host lookup|Connection (?:refused|closed|reset|timed out)',
);

/// Marks of a technical message: a raw reply, code, a path or a status.
final _technical = RegExp(
  r'''[{}<>\[\]\n]|https?://|Exception|Error\b|Instance of|subtype|'''
  r'''Null check|null\b|_[a-z]|[A-Z]+_[A-Z]|\bstatus(?: code)? ?:? ?\d|'''
  r'''prisma|: \d{3}\b''',
);

String? _sentence(String raw) {
  if (_network.hasMatch(raw)) {
    debugPrint('[Error] $raw');
    return noConnectionText;
  }
  final text = raw.replaceFirst(_name, '').trim();
  if (text.isEmpty || text.length > 240 || _technical.hasMatch(text)) {
    return null;
  }
  return text;
}
