import 'package:azaman/models/business_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('A merchant palette and public cover survive product refresh', () {
    final b = BusinessProfile.fromJson({
      'brandAccentColor': '#003846',
      'brandNeutralColor': '#ffeedd',
      'coverPhotoUrl': 'https://example.org/cover',
    }).withProducts([]);
    expect(b.storefrontNeutral, const Color(0xffffeedd));
    expect(b.readableAccentOn(b.storefrontNeutral!), const Color(0xff003846));
    expect(b.coverImageUrl, 'https://example.org/cover');
  });
  test('Unusable colours cannot make labels disappear', () {
    final b = BusinessProfile.fromJson({
      'brandAccentColor': '#ffffff',
      'brandNeutralColor': '#-fffff',
    });
    expect(b.storefrontNeutral, isNull);
    expect(b.readableAccentOn(Colors.white), isNull);
    expect(b.readableAccentOn(Colors.black), Colors.white);
  });
}
