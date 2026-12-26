// lib/business_news/day_data.dart
// =============================================================================
// A PICTURE FOR A DAY: a picture and a few words that stand among the stories
// of the people who follow the business, and go by themselves after 24 hours.
//
//   GET    /ad-posts/active/:businessId   what is up now
//   POST   /ad-posts                      one more
//   DELETE /ad-posts/:id                  down before its time
//
// The server keeps the same words with the same picture once while they are
// up, so a lost answer may be tried again.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart' show Hands;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart'
    show businessServiceProvider;

bool mayShowDay(Hands? h) => h != null && h.can('marketing.publish');

/// Short enough to be read before the next story.
const kDayTitle = 80;
const kDayWords = 280;

@immutable
class DayPicture {
  const DayPicture({
    required this.id,
    required this.title,
    required this.until,
    this.words,
    this.picture,
  });

  final String id;
  final String title;
  final DateTime until;
  final String? words;
  final String? picture;

  /// Null for a row that says too little to be shown.
  static DayPicture? read(Json j) {
    final id = readText(j['id']);
    final title = readText(j['title']);
    final until = readTime(j['expiresAt']);
    if (id == null || title == null || until == null) return null;
    return DayPicture(
      id: id,
      title: title,
      until: until,
      words: readText(j['bodyText']),
      picture: readText(j['mediaUrl']),
    );
  }

  /// "14 hours left", "20 minutes left".
  String left(DateTime now) {
    final rest = until.difference(now);
    if (rest.inMinutes < 1) return 'Going now';
    final (n, name) = rest.inMinutes < 60
        ? (rest.inMinutes, 'minute')
        : ((rest.inMinutes / 60).round(), 'hour');
    return '$n $name${n == 1 ? '' : 's'} left';
  }
}

class DayApi extends BusinessApi {
  DayApi(super.client, super.businessId, {super.upload});

  Future<List<DayPicture>> up() async {
    final body = await read('/ad-posts/active/${inPath(businessId ?? '')}');
    if (body['ads'] is! List) {
      throw const FormatException('The pictures did not come.');
    }
    return readList(body['ads'], DayPicture.read).nonNulls.toList();
  }

  /// Shown only when the server says which one it is and until when.
  Future<DayPicture> show({
    required String title,
    required String words,
    required String picture,
  }) async {
    final res = await client.post('/ad-posts', {
      'businessProfileId': businessId,
      'templateType': 'PROMO',
      'title': title,
      'bodyText': words,
      'mediaUrl': picture,
    }, headers: headers);
    return DayPicture.read(readMap(jsonDecode(res.body))) ??
        (throw const FormatException('The server did not confirm this.'));
  }

  Future<void> takeDown(String id) => remove('/ad-posts/${inPath(id)}');
}

final dayApiProvider = Provider.autoDispose.family<DayApi, String>(
  (ref, businessId) => DayApi(
    ref.watch(apiClientProvider),
    businessId,
    upload: ref.watch(businessServiceProvider),
  ),
);

final dayPicturesProvider = FutureProvider.autoDispose
    .family<List<DayPicture>, String>(
      (ref, id) => ref.watch(dayApiProvider(id)).up(),
    );
