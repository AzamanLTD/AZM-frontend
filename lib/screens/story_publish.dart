// Sending a finished story, shared by the story editors.
//
// The server has no idempotency key for stories, so a failure must say which
// kind it is: one where nothing was posted (safe to try again) or one where
// the answer was lost (trying again can post the story twice).
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/models/story_sale.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/captured_media.dart';

const int storyMaxBytes = 50 * 1024 * 1024;

class StoryPublishFailure implements Exception {
  const StoryPublishFailure(this.message, {this.mayBePosted = false});

  final String message;

  /// True when the story may be live although no confirmation arrived.
  final bool mayBePosted;

  @override
  String toString() => message;
}

class StoryUpload {
  const StoryUpload({
    required this.bytes,
    required this.name,
    required this.type,
    this.sale,
    this.closeFriends = false,
  });

  final Uint8List bytes;
  final String name;
  final MediaType type;

  /// The business it is posted for and what it sells; null for a story of the
  /// member's own.
  final StorySale? sale;

  /// Only the member's close friends see it. A shop's story is for everyone.
  final bool closeFriends;

  /// The same file, posted for a shop or for close friends.
  StoryUpload meant({StorySale? sale, bool closeFriends = false}) =>
      StoryUpload(
        bytes: bytes,
        name: name,
        type: type,
        sale: sale,
        closeFriends: closeFriends && sale == null,
      );
}

/// Reads a picked file as it is, checking its type and size first.
Future<StoryUpload> readStoryMedia(XFile file, {required bool video}) async {
  final type = captureType(file);
  if (type == null || type.type != (video ? 'video' : 'image')) {
    throw const StoryPublishFailure(
      'This file cannot be posted. Choose a supported photo or video.',
    );
  }
  if (await file.length() > storyMaxBytes) {
    throw const StoryPublishFailure(
      'This file is too large to post. Choose one up to 50 MiB.',
    );
  }
  return StoryUpload(
    bytes: await file.readAsBytes(),
    name: file.name,
    type: type,
  );
}

/// Returns the server's id for the story, and only when the server confirmed
/// it; otherwise throws a [StoryPublishFailure].
Future<String> publishStory(
  ApiClient api,
  StoryUpload upload, {
  String? caption,
}) async {
  if (upload.bytes.lengthInBytes > storyMaxBytes) {
    throw const StoryPublishFailure(
      'This story is too large to post. Nothing was sent.',
    );
  }
  http.MultipartRequest build() {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiClient.baseUrl}/stories'),
    );
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        upload.bytes,
        filename: upload.name,
        contentType: upload.type,
      ),
    );
    final words = caption?.trim() ?? '';
    if (words.isNotEmpty) request.fields['caption'] = words;
    final sale = upload.sale;
    if (sale != null) {
      request.fields['linkedBizId'] = sale.businessId;
      request.fields['offers'] = jsonEncode(sale.offers);
    } else if (upload.closeFriends) {
      request.fields['audience'] = 'CLOSE_FRIENDS';
    }
    return request;
  }

  try {
    http.Response response;
    try {
      response = await api.multipart('/stories', build());
    } on StateError catch (error) {
      // After refreshing an expired sign-in the client sends the same request
      // object again, which http forbids. The first attempt was refused with
      // a 401, so sending a fresh request is safe.
      if (!error.message.contains('finalize')) rethrow;
      response = await api.multipart('/stories', build());
    }
    return _confirmedId(response);
  } catch (error) {
    throw storyFailureFor(error);
  }
}

/// Posts a story that shows one of the pictures of what it sells, so nothing
/// is uploaded. [picture] is one of those; without it the server takes the
/// first. Returns the server's id, or throws a [StoryPublishFailure].
Future<String> publishSaleStory(
  ApiClient api,
  StorySale sale, {
  String? caption,
  String? picture,
}) async {
  final words = caption?.trim() ?? '';
  try {
    return _confirmedId(
      await api.post('/stories', {
        'linkedBizId': sale.businessId,
        'offers': sale.offers,
        if (picture != null) 'picture': picture,
        if (words.isNotEmpty) 'caption': words,
      }),
    );
  } catch (error) {
    throw storyFailureFor(error);
  }
}

String _confirmedId(http.Response response) {
  if (_isRefusal(response.statusCode)) throw _refusal(response.statusCode);
  final body = jsonDecode(response.body);
  if (response.statusCode != 201 ||
      body is! Map ||
      body['success'] != true ||
      body['story'] is! Map ||
      body['story']['id'] == null) {
    throw const FormatException('Story not confirmed');
  }
  return '${body['story']['id']}';
}

/// Refusals about what a story sells or who it is for, which the server words
/// for the member.
const _wordedRefusals = {
  'INVALID_OFFERS',
  'OFFERS_NEED_A_BUSINESS',
  'OFFER_NOT_AVAILABLE',
  'OFFER_HAS_NO_PICTURE',
  'INVALID_PICTURE',
  'STORY_LIMIT_REACHED',
  'INVALID_AUDIENCE',
  'NO_CLOSE_FRIENDS',
};

// A request timeout (408) can follow a completed upload, so it is not proof
// that nothing was posted.
bool _isRefusal(int status) => status >= 400 && status < 500 && status != 408;

StoryPublishFailure _refusal(int status) =>
    StoryPublishFailure(switch (status) {
      401 => 'Your story was not posted. Sign in again, then retry.',
      413 => 'Your story was not posted because the file is too large.',
      429 => 'Your story was not posted. Wait a moment, then try again.',
      _ => 'Your story was not posted. You can try again.',
    });

/// Says what [error] means for the person who pressed Publish.
@visibleForTesting
StoryPublishFailure storyFailureFor(Object error) {
  if (error is StoryPublishFailure) return error;
  if (error is ApiException && _isRefusal(error.statusCode)) {
    if (_wordedRefusals.contains(error.code)) {
      return StoryPublishFailure('Your story was not posted. ${error.message}');
    }
    return _refusal(error.statusCode);
  }
  // The server's address was never found, so nothing left the phone.
  if (error is SocketException &&
      error.message.startsWith('Failed host lookup')) {
    return const StoryPublishFailure(
      'Your story was not posted. Check your connection and try again.',
    );
  }
  return const StoryPublishFailure(
    'We could not confirm whether your story was posted.',
    mayBePosted: true,
  );
}
