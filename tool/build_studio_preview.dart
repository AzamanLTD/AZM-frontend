// Builds the local-only canvas separately from the customer application.
import 'dart:io';

const previewDirectory = 'build/studio-preview';
const previewMarker = '<meta name="azaman-studio-canvas" content="1">';

/// Fail closed if another web target wrote its output to the same folder.
/// This is an artifact identity check, not authorization to embed the app.
String studioIndex(String index, String compiled) {
  if (!compiled.contains('azaman-studio-preview-v1') ||
      !index.contains('<base href="/studio-flutter/">') ||
      !index.contains('src="flutter_bootstrap.js"') ||
      index.contains('azaman-studio-canvas') ||
      '<head>'.allMatches(index).length != 1) {
    throw const FormatException('Expected the dedicated Studio canvas build.');
  }
  return index.replaceFirst('<head>', '<head>\n  $previewMarker');
}

Future<void> main() async {
  final root = File.fromUri(Platform.script).parent.parent;
  final out = Directory.fromUri(root.uri.resolve('$previewDirectory/'));
  final index = File.fromUri(out.uri.resolve('index.html'));
  // Invalidate an old build even if compilation later fails.
  if (await index.exists()) {
    final old = await index.readAsString();
    if (old.contains(previewMarker)) {
      await index.writeAsString(old.replaceAll(previewMarker, ''));
    }
  }
  final build = await Process.start(
    Platform.isWindows ? 'flutter.bat' : 'flutter',
    const [
      'build',
      'web',
      '--target=tool/studio_preview.dart',
      '--base-href=/studio-flutter/',
      '--output=$previewDirectory',
      '--pwa-strategy=none',
      '--no-web-resources-cdn',
      '--no-pub',
    ],
    workingDirectory: root.path,
    runInShell: Platform.isWindows,
    mode: ProcessStartMode.inheritStdio,
  );
  final result = await build.exitCode;
  if (result != 0) {
    exitCode = result;
    return;
  }
  final script = File.fromUri(out.uri.resolve('main.dart.js'));
  final tagged = studioIndex(
    await index.readAsString(),
    await script.readAsString(),
  );
  await index.writeAsString(tagged, flush: true);
  stdout.writeln('Local Studio preview ready in $previewDirectory.');
}
