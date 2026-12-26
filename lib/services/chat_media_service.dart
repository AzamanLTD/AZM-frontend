// =============================================================================
// CHAT MEDIA SERVICE — Phase UI-3 (2026-05-26)
//
// Wraps the four typed multipart upload endpoints and the link-preview
// endpoint shipped in BE PR Phase UI-3:
//
//   • POST /api/chat/upload/image    → 10MB, jpg/png/webp/heic/gif
//   • POST /api/chat/upload/audio    →  5MB, m4a/mp4/webm/ogg/aac/wav
//   • POST /api/chat/upload/video    → 50MB, mp4/mov/webm
//   • POST /api/chat/upload/document → 25MB, pdf/docx/xlsx/pptx/txt/csv
//   • POST /api/chat/link-preview    → returns Open Graph metadata
//
// Returns typed `ChatMediaUploadResult` envelopes that callers feed into
// `directMessageController.sendMessage` (or the future ticket message
// endpoint) alongside `messageType: IMAGE | VIDEO | AUDIO | DOCUMENT | LINK`.
//
// This service is the single entry point for Tasks 4 and 5 to attach media
// to ticket messages and to render media-vault grids.
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/api_client.dart';

/// Canonical envelope returned by every typed upload. Fields are nullable
/// because not every kind populates every field (audio carries duration +
/// waveform, video carries duration only, image/document carry neither).
class ChatMediaUploadResult {
  final String url;
  final String? mimeType;
  final int? size;
  final String? filename;
  final int? duration;
  final List<int>? waveformPeaks;

  /// Pixel size of a photo or video, as the upload measured it.
  final int? width;
  final int? height;

  const ChatMediaUploadResult({
    required this.url,
    this.mimeType,
    this.size,
    this.filename,
    this.duration,
    this.waveformPeaks,
    this.width,
    this.height,
  });

  factory ChatMediaUploadResult.fromJson(Map<String, dynamic> json) {
    final waveform = json['waveformPeaks'];
    return ChatMediaUploadResult(
      url: (json['url'] ?? '').toString(),
      mimeType: json['mimeType']?.toString(),
      size: json['size'] is int ? json['size'] as int : null,
      filename: json['filename']?.toString(),
      duration: json['duration'] is int ? json['duration'] as int : null,
      waveformPeaks: waveform is List
          ? waveform.whereType<int>().toList()
          : null,
      width: json['width'] is int ? json['width'] as int : null,
      height: json['height'] is int ? json['height'] as int : null,
    );
  }
}

/// Server-fetched Open Graph metadata for a URL. Mirror of the
/// `LinkPreviewCache` row shape with a `status` discriminator so the FE
/// can render a plain link if the server couldn't resolve the metadata.
class LinkPreview {
  final String url;
  final String? title;
  final String? description;
  final String? image;
  final String? favicon;
  final String? siteName;
  final String status;

  const LinkPreview({
    required this.url,
    this.title,
    this.description,
    this.image,
    this.favicon,
    this.siteName,
    this.status = 'OK',
  });

  bool get hasUsefulMetadata =>
      status == 'OK' && (title != null || description != null || image != null);

  factory LinkPreview.fromJson(Map<String, dynamic> json) {
    return LinkPreview(
      url: (json['url'] ?? '').toString(),
      title: json['title']?.toString(),
      description: json['description']?.toString(),
      image: json['image']?.toString(),
      favicon: json['favicon']?.toString(),
      siteName: json['siteName']?.toString(),
      status: (json['status'] ?? 'OK').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'url': url,
    if (title != null) 'title': title,
    if (description != null) 'description': description,
    if (image != null) 'image': image,
    if (favicon != null) 'favicon': favicon,
    if (siteName != null) 'siteName': siteName,
    'status': status,
  };
}

/// Each authenticated attempt needs a new file stream. Only ApiClient
/// decides whether to retry after a rejected session.
class ChatUploadRequest extends http.MultipartRequest {
  ChatUploadRequest(
    super.method,
    super.url,
    this.buildFile, {
    this.onProgress,
    this.stop,
  });
  final Future<http.MultipartFile> Function() buildFile;

  /// How much of the body has left, from 0 to 1.
  final void Function(double)? onProgress;

  /// Completes when the upload is not wanted any more.
  final Future<void>? stop;

  /// How long nothing at all may move. A big video on a slow connection takes
  /// minutes and is fine; a connection that stands still is not.
  static const stall = Duration(seconds: 90);

  Future<http.MultipartRequest> freshBody() => _body();

  Future<http.MultipartRequest> _body({
    Future<void>? abort,
    void Function(double)? onPart,
  }) async {
    final body = _CountedUpload(method, url, abort, onPart)
      ..followRedirects = false
      ..headers.addAll(headers)
      ..fields.addAll(fields);
    body.files.add(await buildFile());
    return body;
  }

  @override
  Future<http.StreamedResponse> send() async {
    final abort = Completer<void>();
    void end() {
      if (!abort.isCompleted) abort.complete();
    }

    var stalled = false;
    Timer? watch;
    void moved() {
      watch?.cancel();
      watch = Timer(stall, () {
        stalled = true;
        end();
      });
    }

    unawaited(stop?.then((_) => end()));
    try {
      final body = await _body(
        abort: abort.future,
        onPart: (part) {
          moved();
          onProgress?.call(part);
        },
      );
      moved();
      return await body.send();
    } catch (_) {
      if (stalled) throw TimeoutException('The upload stood still', stall);
      rethrow;
    } finally {
      watch?.cancel();
    }
  }
}

class _CountedUpload extends http.MultipartRequest with http.Abortable {
  _CountedUpload(super.method, super.url, this.abortTrigger, this.onPart);

  @override
  final Future<void>? abortTrigger;
  final void Function(double)? onPart;

  @override
  http.ByteStream finalize() {
    final body = super.finalize();
    final heard = onPart;
    if (heard == null) return body;
    final total = contentLength;
    var sent = 0;
    return http.ByteStream(
      body.map((bytes) {
        sent += bytes.length;
        if (total > 0) heard(sent / total);
        return bytes;
      }),
    );
  }
}

class ChatMediaService {
  ChatMediaService._();
  static final ChatMediaService instance = ChatMediaService._();

  /// Upload a still image (camera or gallery). Backend caps at 10MB and only
  /// accepts `image/*` mime types.
  Future<ChatMediaUploadResult> uploadImage(File file) =>
      _uploadFile(endpoint: '/chat/upload/image', file: file);

  /// Upload a voice note. `duration` (seconds) and `waveformPeaks` (50-bucket
  /// integer array) are optional but strongly recommended — the server stores
  /// both verbatim so the receiver bubble can render the waveform and label
  /// without re-decoding the audio.
  Future<ChatMediaUploadResult> uploadAudio(
    File file, {
    int? durationSeconds,
    List<int>? waveformPeaks,
  }) => _uploadFile(
    endpoint: '/chat/upload/audio',
    file: file,
    extraFields: {
      if (durationSeconds != null) 'duration': '$durationSeconds',
      if (waveformPeaks != null) 'waveformPeaks': jsonEncode(waveformPeaks),
    },
  );

  /// Upload a video. `duration` (seconds) is optional. The backend caps at
  /// 50MB; longer-than-2-minute clips should be transcoded client-side first.
  Future<ChatMediaUploadResult> uploadVideo(
    File file, {
    int? durationSeconds,
  }) => _uploadFile(
    endpoint: '/chat/upload/video',
    file: file,
    extraFields: {if (durationSeconds != null) 'duration': '$durationSeconds'},
  );

  /// Upload a document (PDF, Word, Excel, etc.). Backend caps at 25MB.
  Future<ChatMediaUploadResult> uploadDocument(File file) =>
      _uploadFile(endpoint: '/chat/upload/document', file: file);

  /// Resolve Open Graph metadata for a URL. Server caches successful fetches
  /// for 24h and failures for 1h, so calling this on every message render is
  /// safe — the network round-trip happens at most once per URL per day.
  Future<LinkPreview?> fetchLinkPreview(String url) async {
    if (url.isEmpty) return null;
    try {
      final res = await apiClient.post('/chat/link-preview', {'url': url});
      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body);
      final preview = body['preview'];
      if (preview is Map<String, dynamic>) {
        return LinkPreview.fromJson(preview);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Uploads the [file] of an unsent [message] by the route for its kind.
  Future<ChatMediaUploadResult> uploadMessageFile(
    ChatMessage message,
    File file, {
    void Function(double)? onProgress,
    Future<void>? stop,
  }) => _uploadFile(
    endpoint: switch (message.kind) {
      MessageKind.video => '/chat/upload/video',
      MessageKind.audio => '/chat/upload/audio',
      MessageKind.document => '/chat/upload/document',
      _ => '/chat/upload/image',
    },
    file: file,
    type: switch (message.mediaMimeType) {
      final String mime when mime.contains('/') => MediaType.parse(mime),
      _ => null,
    },
    extraFields: {
      if (message.mediaDuration != null) 'duration': '${message.mediaDuration}',
      if (message.waveformPeaks != null)
        'waveformPeaks': jsonEncode(message.waveformPeaks),
    },
    onProgress: onProgress,
    stop: stop,
  );

  // ── Internal ─────────────────────────────────────────────────────────────

  Future<ChatMediaUploadResult> uploadCapture(
    List<int> bytes, {
    required String name,
    required MediaType type,
  }) async {
    final video = type.type == 'video';
    if ((!video && type.type != 'image') ||
        bytes.isEmpty ||
        bytes.length > (video ? 50 : 10) * 1024 * 1024) {
      throw const FormatException();
    }
    final endpoint = video ? '/chat/upload/video' : '/chat/upload/image';
    final request = ChatUploadRequest(
      'POST',
      Uri.parse('${ApiClient.baseUrl}$endpoint'),
      () async => http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: name,
        contentType: type,
      ),
    );
    return _sendUpload(endpoint, request);
  }

  Future<ChatMediaUploadResult> _uploadFile({
    required String endpoint,
    required File file,
    MediaType? type,
    Map<String, String> extraFields = const {},
    void Function(double)? onProgress,
    Future<void>? stop,
  }) async {
    final uri = Uri.parse('${ApiClient.baseUrl}$endpoint');
    final request = ChatUploadRequest(
      'POST',
      uri,
      () => http.MultipartFile.fromPath(
        'file',
        file.path,
        contentType: type ?? _guessMediaType(file.path),
      ),
      onProgress: onProgress,
      stop: stop,
    )..fields.addAll(extraFields);
    return _sendUpload(endpoint, request);
  }

  Future<ChatMediaUploadResult> _sendUpload(
    String endpoint,
    http.MultipartRequest request,
  ) async {
    // The request itself gives up when it stands still.
    final response = await apiClient.multipart(
      endpoint,
      request,
      timeout: const Duration(hours: 1),
    );
    if (response.statusCode != 200) {
      throw ChatMediaUploadException(
        statusCode: response.statusCode,
        body: response.body,
      );
    }
    final body = jsonDecode(response.body);
    if (body is! Map<String, dynamic> ||
        body['url'] is! String ||
        (body['url'] as String).trim().isEmpty) {
      throw const ChatMediaUploadException(
        statusCode: 0,
        body: 'Malformed response',
      );
    }
    return ChatMediaUploadResult.fromJson(body);
  }

  /// Best-effort mime guess from extension. The backend has its own filter so
  /// this is purely to label the upload for nicer error messages and to set
  /// Content-Type on the multipart part.
  MediaType? _guessMediaType(String path) {
    final ext = path.toLowerCase().split('.').last;
    switch (ext) {
      case 'jpg':
      case 'jpeg':
        return MediaType('image', 'jpeg');
      case 'png':
        return MediaType('image', 'png');
      case 'gif':
        return MediaType('image', 'gif');
      case 'webp':
        return MediaType('image', 'webp');
      case 'heic':
        return MediaType('image', 'heic');
      case 'm4a':
      case 'mp4a':
        return MediaType('audio', 'mp4');
      case 'mp3':
        return MediaType('audio', 'mpeg');
      case 'webm':
        return MediaType('audio', 'webm');
      case 'ogg':
      case 'oga':
        return MediaType('audio', 'ogg');
      case 'wav':
        return MediaType('audio', 'wav');
      case 'aac':
        return MediaType('audio', 'aac');
      case 'mp4':
      case 'mov':
        return MediaType('video', 'mp4');
      case 'pdf':
        return MediaType('application', 'pdf');
      case 'doc':
        return MediaType('application', 'msword');
      case 'docx':
        return MediaType(
          'application',
          'vnd.openxmlformats-officedocument.wordprocessingml.document',
        );
      case 'xls':
        return MediaType('application', 'vnd.ms-excel');
      case 'xlsx':
        return MediaType(
          'application',
          'vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        );
      case 'ppt':
        return MediaType('application', 'vnd.ms-powerpoint');
      case 'pptx':
        return MediaType(
          'application',
          'vnd.openxmlformats-officedocument.presentationml.presentation',
        );
      case 'txt':
        return MediaType('text', 'plain');
      case 'csv':
        return MediaType('text', 'csv');
      default:
        return null;
    }
  }
}

class ChatMediaUploadException implements Exception {
  final int statusCode;
  final String body;
  const ChatMediaUploadException({
    required this.statusCode,
    required this.body,
  });

  @override
  String toString() => 'ChatMediaUploadException($statusCode): $body';
}
