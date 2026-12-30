import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

typedef ChatExport = ({Uint8List bytes, String name, String mime});

const _formats = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'image/heic': 'heic',
  'image/heif': 'heif',
  'image/avif': 'avif',
  'video/mp4': 'mp4',
  'video/quicktime': 'mov',
  'video/webm': 'webm',
  'video/3gpp': '3gp',
  'video/x-m4v': 'm4v',
};

/// Supply the system picker directly. The viewer must not leave an unrelated
/// copy of every picture in temporary storage after a save or a cancellation.
Future<ChatExport?> readChatExport({
  required String url,
  String? localPath,
  required bool video,
  required bool Function() allowed,
  http.Client Function()? openClient,
}) async {
  if (!allowed()) return null;
  final max = (video ? 50 : 10) * 1024 * 1024;
  const failed = FormatException('This file could not be copied.');
  const timeout = Duration(seconds: 30);
  http.Client? client;
  try {
    final local = localPath == null ? null : File(localPath);
    final onPhone = local != null && await local.exists();
    if (!allowed()) return null;
    final Stream<List<int>> stream;
    final int? length;
    String? mime;
    if (onPhone) {
      length = await local.length();
      final suffix = local.path.split('.').last.toLowerCase();
      mime = _formats.entries.where((e) => e.value == suffix).firstOrNull?.key;
      stream = local.openRead();
    } else {
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !['http', 'https'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw failed;
      }
      client = openClient?.call() ?? http.Client();
      final response = await client
          .send(http.Request('GET', uri)..followRedirects = false)
          .timeout(timeout);
      if (!allowed()) return null;
      if (response.statusCode != 200) throw failed;
      mime = response.headers['content-type']
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      if (mime == 'application/octet-stream') mime = null;
      length = response.contentLength;
      stream = response.stream;
    }
    mime ??= video ? 'video/mp4' : 'image/jpeg';
    final suffix = _formats[mime];
    if (suffix == null ||
        mime.startsWith('video/') != video ||
        (length != null && (length < 1 || length > max))) {
      throw failed;
    }
    if (!allowed()) return null;
    final data = BytesBuilder(copy: false);
    await for (final chunk in stream.timeout(timeout)) {
      if (!allowed()) return null;
      if (data.length + chunk.length > max) throw failed;
      data.add(chunk);
    }
    if (!allowed()) return null;
    if (data.isEmpty || (length != null && data.length != length)) throw failed;
    return (
      bytes: data.takeBytes(),
      name: 'azaman_${DateTime.now().microsecondsSinceEpoch}.$suffix',
      mime: mime,
    );
  } finally {
    client?.close();
  }
}
