import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Route requests exclusively through the demo, even in ordinary test builds.
class _LocalApi extends Fake implements ApiClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => (await DemoServer.get(endpoint))!;
}

void main() {
  setUp(() => DemoState.instance.reset());

  test(
    'Stay search profile IDs load dated hotel events in the real service',
    () async {
      final service = MarketplaceBookingService(apiClient: _LocalApi());
      final hotels =
          DemoMarketplaceSeed.searchBusinesses(
                category: 'HOSPITALITY',
              )['businesses']
              as List;
      expect(hotels, hasLength(2));
      final events = <String>{};
      final posters = <String?>{};
      for (final hotel in hotels) {
        final id = hotel['id'] as String;
        final stories = await service.getEventStories(id);
        final now = DateTime.now().toUtc();
        expect(stories.every((story) => story.businessProfileId == id), isTrue);
        final event = stories.singleWhere(
          (story) => stayEventTitle(story, id, now) != null,
        );
        expect(events.add(event.id), isTrue);
        expect(event.userId, hotel['userId'].toString());
        expect(event.mediaUrl, startsWith('art:stay:'));
        expect(posters.add(event.mediaUrl), isTrue);
        expect(azArtFromUrl(event.mediaUrl), isNotNull);
        expect(
          event.eventStartsAt!.isAfter(now.add(const Duration(days: 1))),
          isTrue,
        );
        expect(
          event.expiresAt.difference(event.eventStartsAt!),
          const Duration(hours: 3),
        );
        expect(stayEventTitle(event, id, event.expiresAt), isNull);
        expect(stayEventTitle(event, 'different-hotel', now), isNull);
        expect(
          stayEventDetails(event, hotel['businessName'] as String),
          contains('GMT'),
        );
        expect(
          storyGroupFromBusinessStories([event]).stories.single.linkedBizId,
          id,
        );
      }
    },
  );

  test('internal profile and public code resolve the same story IDs', () async {
    final service = MarketplaceBookingService(apiClient: _LocalApi());
    for (final profile in DemoMarketplaceSeed.allBusinesses()) {
      final id = profile['id'] as String;
      final fromProfile = await service.getBusinessStories(id);
      final fromCode = await service.getBusinessStories(
        profile['bizId'] as String,
      );
      expect(fromProfile, isNotEmpty);
      expect(fromProfile.map((e) => e.id), fromCode.map((e) => e.id));
      expect(
        fromProfile.every((story) => story.businessProfileId == id),
        isTrue,
      );
    }
  });
}
