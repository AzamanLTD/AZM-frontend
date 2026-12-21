import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

const receiptByteLimit = 3 * 1024 * 1024;

String? receiptSubtype(Uint8List bytes) {
  if (bytes.length > receiptByteLimit) return null;
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'jpeg';
  }
  const png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  if (bytes.length >= png.length &&
      List.generate(png.length, (i) => i).every((i) => bytes[i] == png[i])) {
    return 'png';
  }
  return null;
}

/// ApiClient retries the same request after refreshing an expired session.
/// Multipart bodies are single-use, so each attempt builds its own file stream.
class ReceiptRequest extends http.MultipartRequest {
  ReceiptRequest(Uri url, this.bytes, this.subtype) : super('POST', url);

  final Uint8List bytes;
  final String subtype;

  @override
  Future<http.StreamedResponse> send() {
    final request = http.MultipartRequest(method, url)
      ..followRedirects = false
      ..headers.addAll(headers)
      ..fields.addAll(fields)
      ..files.add(
        http.MultipartFile.fromBytes(
          'receipt',
          bytes,
          filename: 'receipt.$subtype',
          contentType: MediaType('image', subtype),
        ),
      );
    return request.send();
  }
}
