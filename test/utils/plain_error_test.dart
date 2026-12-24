// What a person reads when something fails: a plain sentence, never a status
// code, an exception name or a raw reply.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/utils/plain_error.dart';

ApiException _api(int status, String message, {String? code}) =>
    ApiException(message: message, statusCode: status, code: code);

void main() {
  const fallback = 'Something went wrong. Try again.';

  test('no connection reads the same however it arrives', () {
    for (final error in <Object>[
      const SocketException('Failed host lookup: x', port: 443),
      http.ClientException('Connection closed'),
      TimeoutException('late'),
      const HandshakeException('bad'),
      Exception('SocketException: Connection refused'),
      // Text a provider kept from an earlier error.
      "ClientException with SocketException: Failed host lookup: 'a.b'",
    ]) {
      expect(plainError(error), noConnectionText, reason: '$error');
    }
  });

  test('a server fault never shows the server\'s own text', () {
    expect(
      plainError(_api(500, 'Invalid `prisma.user.findMany()` invocation')),
      serverFaultText,
    );
    expect(plainError(_api(503, 'x')), serverFaultText);
  });

  test('a refusal keeps the server\'s sentence', () {
    const words = 'This name is taken. Pick another.';
    expect(plainError(_api(409, words)), words);
    expect(plainError(MarketplaceBookingException(words)), words);
    expect(plainError(Exception(words)), words);
    expect(
      plainError(
        const BusinessServiceException(statusCode: 409, message: words),
      ),
      words,
    );
  });

  test('a stopped confirmation keeps its own words', () {
    expect(
      plainError(const SecondFactorCancelled()),
      'Not confirmed, so nothing was sent.',
    );
  });

  test('an ended session asks to sign in', () {
    expect(
      plainError(_api(401, 'jwt', code: 'TOKEN_EXPIRED')),
      'Sign in again to go on.',
    );
  });

  test('anything technical becomes the fallback', () {
    for (final error in <Object?>[
      null,
      TypeError(),
      StateError('Upload was not confirmed'),
      const FormatException('Unexpected character (at character 1)\n<html>'),
      Exception('Failed to load: {"success":false,"message":"no"}'),
      _api(400, 'Request failed with status 400'),
      _api(400, 'VALIDATION_ERROR on user_id'),
      'type \'Null\' is not a subtype of type \'String\'',
    ]) {
      expect(plainError(error), fallback, reason: '$error');
    }
    expect(plainError(null, fallback: 'Not saved.'), 'Not saved.');
  });
}
