// Reads lib/ for the house rules that no lint covers.

import 'dart:io';

/// One call found in the source: where it is and everything between its
/// brackets.
class SourceCall {
  const SourceCall(this.path, this.line, this.arguments);

  final String path;
  final int line;
  final String arguments;

  @override
  String toString() => '$path:$line';
}

String sourcePath(File f) => f.path.replaceAll(r'\', '/');

Iterable<File> dartFiles([String root = 'lib']) => Directory(root)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

/// [source] with every line comment blanked, so prose about a widget is not
/// a widget. Line numbers stay right.
String codeOf(String source) => source
    .split('\n')
    .map((l) => l.trimLeft().startsWith('//') ? '' : l)
    .join('\n');

/// The index of the bracket that closes the one at [open]. Brackets inside
/// strings do not count.
int closingBracket(String s, int open) {
  var depth = 0;
  String? quote;
  for (var i = open; i < s.length; i++) {
    final c = s[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
    } else if (c == "'" || c == '"') {
      quote = c;
    } else if (c == '/' && i + 1 < s.length && s[i + 1] == '/') {
      final end = s.indexOf('\n', i);
      if (end < 0) return -1;
      i = end;
    } else if (c == '(') {
      depth++;
    } else if (c == ')') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

/// Every call in lib/ whose name matches [name], a pattern ending just
/// before the opening bracket.
Iterable<SourceCall> callsTo(String name, {String root = 'lib'}) sync* {
  final pattern = RegExp('$name\\(');
  for (final f in dartFiles(root)) {
    final s = codeOf(f.readAsStringSync());
    for (final m in pattern.allMatches(s)) {
      final open = m.end - 1;
      final close = closingBracket(s, open);
      yield SourceCall(
        sourcePath(f),
        '\n'.allMatches(s.substring(0, m.start)).length + 1,
        s.substring(open, close < 0 ? s.length : close + 1),
      );
    }
  }
}
