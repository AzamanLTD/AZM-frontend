// lib/business_news/news_data.dart
// =============================================================================
// WHAT A BUSINESS TELLS THE PEOPLE WHO FOLLOW IT, as the server keeps it.
//
//   GET  /business-os/marketing/followers           how many, and who wants news
//   GET  /business-os/marketing/broadcast/history   what went out, newest first
//   POST /business-os/marketing/broadcast           one more
//
// The server lets out a few a week and sends the same words only once, so a
// lost answer may be tried again.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart' show Hands;
import 'package:azaman/services/api_client.dart';

bool maySeeNews(Hands? h) =>
    h != null && (h.can('marketing.view') || h.can('followers.broadcast'));

bool maySendNews(Hands? h) =>
    h != null && (h.can('followers.broadcast') || h.can('marketing.publish'));

/// As long as the server takes.
const kNewsWords = 1000;
const kNewsTitle = 120;

@immutable
class SentNews {
  const SentNews({
    required this.id,
    required this.words,
    this.title,
    this.to,
    this.at,
  });

  final String id;
  final String words;
  final String? title;

  /// How many people have it. Null when the server did not say.
  final int? to;
  final DateTime? at;

  factory SentNews.fromJson(Json j) => SentNews(
    id: readText(j['id']) ?? '',
    words: readText(j['message']) ?? '',
    title: readText(j['title']),
    to: readInt(j['recipientCount']),
    at: readTime(j['sentAt']),
  );
}

/// The page: who follows, what may still go out, and what went out.
@immutable
class NewsDesk {
  const NewsDesk({
    required this.sent,
    this.followers,
    this.wanted,
    this.newOnes,
    this.perWeek,
    this.left,
    this.nextAt,
  });

  final List<SentNews> sent;
  final int? followers;

  /// How many of them want its news. The rest follow and said no to news.
  final int? wanted;
  final int? newOnes;
  final int? perWeek;
  final int? left;

  /// When the next one may go, once none is left.
  final DateTime? nextAt;

  bool get full => left == 0;
}

class NewsApi extends BusinessApi {
  NewsApi(super.client, super.businessId);

  static const _root = '/business-os/marketing';

  Future<NewsDesk> desk() async {
    final (people, history) = await (
      read('$_root/followers'),
      read('$_root/broadcast/history?limit=30'),
    ).wait;
    if (history['broadcasts'] is! List) {
      throw const FormatException('The news did not come.');
    }
    final who = readMap(people['data']);
    return NewsDesk(
      sent: readList(history['broadcasts'], SentNews.fromJson),
      followers: readInt(who['total']),
      wanted: readInt(who['wantNews']),
      newOnes: readInt(who['newThisMonth']),
      perWeek: readInt(history['perWeek']),
      left: readInt(history['leftThisWeek']),
      nextAt: readTime(history['nextAt']),
    );
  }

  /// How many people have it now.
  Future<int?> send(String words, String title) async => readInt(
    (await post('$_root/broadcast', {
      'message': words,
      if (title.isNotEmpty) 'title': title,
    }))['sentTo'],
  );
}

final newsApiProvider = Provider.autoDispose.family<NewsApi, String>(
  (ref, businessId) => NewsApi(ref.watch(apiClientProvider), businessId),
);

final newsDeskProvider = FutureProvider.autoDispose.family<NewsDesk, String>(
  (ref, id) => ref.watch(newsApiProvider(id)).desk(),
);

/// "1 person", "12 people".
String people(int n) => n == 1 ? '1 person' : '$n people';
