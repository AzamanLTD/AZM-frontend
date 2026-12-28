import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

/// The initial rail is keyed by public code. As in the real API, writes and
/// subsequent reads use the internal BusinessProfile.id.
class _Follows {
  final businesses = DemoMarketplaceSeed.allBusinesses();
  final cards = <String, Map<String, dynamic>>{};
  final news = <String, bool>{};

  _Follows() {
    for (final item in DemoMarketplaceSeed.getFollowing().reversed) {
      final business = businesses
          .where((b) => b['bizId'] == item['id'])
          .firstOrNull;
      if (business != null) follow(business, seed: item);
    }
  }

  void follow(Map<String, dynamic> business, {Map<String, dynamic>? seed}) {
    final id = business['id'] as String;
    cards.putIfAbsent(
      id,
      () => {
        ...?seed,
        'id': id,
        for (final key in [
          'bizId',
          'businessName',
          'category',
          'logoUrl',
          'isVerified',
          'averageRating',
        ])
          key: business[key],
        'coverPhotoUrl': business['coverPhotoUrl'] ?? business['coverImageUrl'],
        if (seed == null)
          'followedAt': DateTime.now().toUtc().toIso8601String(),
      },
    );
    news.putIfAbsent(id, () => true);
  }
}

DemoReply? followHandler(DemoCall call) {
  if (!call.path.startsWith('/follows')) return null;
  final parts = Uri.parse(call.endpoint).pathSegments;
  if (parts.firstOrNull != 'follows') return null;
  final state =
      DemoState.instance.bucket('follows').putIfAbsent('session', _Follows.new)
          as _Follows;
  if (call.isRead && call.path == '/follows/following') {
    final limit = int.tryParse(call.query['limit'] ?? '') ?? 50;
    final offset = int.tryParse(call.query['offset'] ?? '') ?? 0;
    if (limit < 1 || offset < 0) return DemoReply.error(400, 'Check the page.');
    return DemoReply.ok({
      'success': true,
      'following': state.cards.values
          .toList()
          .reversed
          .skip(offset)
          .take(limit > 100 ? 100 : limit)
          .toList(),
    });
  }
  final checking = call.isRead && parts.length == 3 && parts[1] == 'check';
  final posting = call.method == 'POST' && parts.length == 1;
  final removing = call.method == 'DELETE' && parts.length == 2;
  final setting =
      call.method == 'PUT' && parts.length == 3 && parts.last == 'news';
  if (!checking && !posting && !removing && !setting) return null;
  final key = posting
      ? call.body['businessProfileId']
      : checking
      ? parts.last
      : parts[1];
  final business = state.businesses
      .where((b) => b['id'] == key || (checking && b['bizId'] == key))
      .firstOrNull;
  if (business == null) return DemoReply.error(400, 'Business not found.');
  final id = business['id'] as String;
  if (checking) {
    return DemoReply.ok({
      'success': true,
      'isFollowing': state.cards.containsKey(id),
      'news': state.news[id],
    });
  }
  if (posting) {
    state.follow(business);
    return const DemoReply.created({'success': true});
  }
  if (setting) {
    final wanted = call.body['wanted'];
    if (wanted is! bool) {
      return DemoReply.error(400, 'Say whether you want its news.');
    }
    if (!state.cards.containsKey(id)) {
      return DemoReply.error(404, 'You do not follow this shop.');
    }
    state.news[id] = wanted;
    return DemoReply.ok({'success': true, 'news': wanted});
  }
  state.cards.remove(id);
  state.news.remove(id);
  return const DemoReply.ok({'success': true});
}
