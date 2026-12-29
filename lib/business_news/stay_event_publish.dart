import 'dart:convert';

import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/api_client.dart';
import 'package:http/http.dart' as http;

/// Dates on the hotel desk are Ghana wall time, which is UTC all year.
class StayEventDraft {
  const StayEventDraft({
    required this.businessId,
    required this.title,
    required this.start,
    required this.end,
    this.eventLocation = '',
    this.capacity = '',
  });

  final String businessId;
  final String title;
  final String eventLocation;
  final String capacity;

  static String? capacityIssue(String input) {
    final value = input.trim();
    if (value.isEmpty) return null;
    if (!RegExp(r'^[1-9][0-9]{0,5}$').hasMatch(value) ||
        int.parse(value) > 100000) {
      return 'Enter a whole number from 1 to 100,000 or leave the limit blank.';
    }
    return null;
  }

  final DateTime start;
  final DateTime end;

  static String? locationIssue(String value) {
    final location = value.trim();
    if (location.length > 120) return 'Use up to 120 characters for the venue.';
    if (RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]').hasMatch(value)) {
      return 'Keep the venue on one line.';
    }
    return null;
  }

  String get caption {
    final clean = title
        .replaceAll(RegExp(r'(^|\s)#event(?=\s|$)', caseSensitive: false), ' ')
        .trim();
    return '#event $clean';
  }

  String? problem(DateTime now) {
    if (businessId.trim().isEmpty) return 'Choose the hotel again.';
    if (caption.trim() == '#event') return 'Give your event a name.';
    if (caption.length > 500) return 'Shorten the event name and details.';
    final issue = locationIssue(eventLocation) ?? capacityIssue(capacity);
    if (issue != null) return issue;
    if (!start.isAfter(now)) return 'Choose a future start time.';
    if (!end.isAfter(start)) return 'Choose an end after the start.';
    if (end.isAfter(now.add(const Duration(days: 365)))) {
      return 'The event must end within the next 365 days.';
    }
    return null;
  }

  /// The business story contract accepts UTC times with millisecond precision.
  String _utc(DateTime date) => DateTime.fromMillisecondsSinceEpoch(
    date.millisecondsSinceEpoch,
    isUtc: true,
  ).toIso8601String();

  Future<void> publish(ApiClient api, StoryUpload media) async {
    final issue = problem(DateTime.now());
    if (issue != null) throw StoryPublishFailure(issue);
    if (media.sale != null ||
        media.closeFriends ||
        media.bytes.isEmpty ||
        media.bytes.length > storyMaxBytes ||
        !const {'image', 'video'}.contains(media.type.type)) {
      throw const StoryPublishFailure('Choose a photo or video up to 50 MiB.');
    }
    final venue = eventLocation.trim();
    final limit = int.tryParse(capacity.trim());
    final from = _utc(start);
    final to = _utc(end);
    try {
      // Rebuild the stream only on a confirmed token renewal. Never replay
      // an unknown response because stories have no idempotency key.
      final response = await api.uploadFile(
        () async =>
            http.MultipartRequest(
                'POST',
                Uri.parse('${ApiClient.baseUrl}/stories'),
              )
              ..fields.addAll({
                'linkedBizId': businessId,
                'caption': caption,
                'eventStartsAt': from,
                'eventEndsAt': to,
                if (venue.isNotEmpty) 'eventLocation': venue,
                if (limit != null) 'eventCapacity': limit.toString(),
              })
              ..files.add(
                http.MultipartFile.fromBytes(
                  'file',
                  media.bytes,
                  filename: media.name,
                  contentType: media.type,
                ),
              ),
      );
      if (response.statusCode >= 400 &&
          response.statusCode < 500 &&
          response.statusCode != 408) {
        throw ApiException(
          statusCode: response.statusCode,
          message: 'Event refused.',
        );
      }
      final body = jsonDecode(response.body);
      final story = body is Map ? body['story'] : null;
      if (response.statusCode != 201 ||
          body is! Map ||
          body['success'] != true ||
          story is! Map ||
          (story['id']?.toString().trim() ?? '').isEmpty ||
          story['businessProfileId'] != businessId ||
          (story['eventLocation'] ?? '') != venue ||
          story['eventCapacity'] != limit ||
          (limit != null && story['eventCapacity'] is! int) ||
          DateTime.tryParse('${story['eventStartsAt']}') !=
              DateTime.parse(from) ||
          DateTime.tryParse('${story['eventEndsAt']}') != DateTime.parse(to) ||
          DateTime.tryParse('${story['expiresAt']}') != DateTime.parse(to)) {
        throw const FormatException('Missing event confirmation');
      }
    } catch (e) {
      if (e is ApiException && e.statusCode == 403) {
        throw const StoryPublishFailure(
          'You cannot publish for this hotel. Check your access.',
        );
      }
      final failure = storyFailureFor(e);
      if (!failure.mayBePosted) throw failure;
      throw const StoryPublishFailure(
        'We could not confirm this event. Check the hotel’s stories before posting again.',
        mayBePosted: true,
      );
    }
  }
}
