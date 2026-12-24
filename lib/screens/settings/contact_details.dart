import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';

/// How Azaman can reach this person, as the server said it.
@immutable
class ContactDetails {
  const ContactDetails({this.phone, this.phoneVerified, this.email});

  /// Null when none is saved.
  final String? phone;

  /// Null when the server did not say.
  final bool? phoneVerified;
  final String? email;

  factory ContactDetails.fromJson(Object? body) {
    final data = body is Map ? (body['data'] ?? body) : null;
    final user = data is Map && data['user'] is Map ? data['user'] : data;
    if (user is! Map) throw const FormatException('No profile in the answer.');
    String? text(Object? v) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty ? null : s;
    }

    final verified = user['phoneVerified'];
    return ContactDetails(
      phone: text(user['phoneNumber'] ?? user['phone']),
      phoneVerified: verified is bool ? verified : null,
      email: text(user['email']),
    );
  }
}

final contactDetailsProvider = FutureProvider.autoDispose<ContactDetails>((
  ref,
) async {
  final res = await ref.watch(apiClientProvider).get('/users/profile');
  return ContactDetails.fromJson(jsonDecode(res.body));
});

/// The country part and the last four digits: enough to know which number it
/// is, not enough for someone reading over a shoulder.
String maskedPhone(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 8) return '•••';
  final last = digits.substring(digits.length - 4);
  final head = digits.length > 10
      ? '+${digits.substring(0, digits.length - 9)}'
      : digits.substring(0, 2);
  return '$head •• ••• $last';
}

/// The first letter and the mail service.
String maskedEmail(String email) {
  final at = email.lastIndexOf('@');
  if (at < 1) return '•••';
  return '${email.substring(0, 1)}•••${email.substring(at)}';
}
