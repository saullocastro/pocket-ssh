import 'dart:math' as math;

import 'package:xterm/xterm.dart';

/// Programs can put a link behind any text (OSC 8), as Claude Code and `ls
/// --hyperlink` do. The terminal shows only the text; this keeps the last
/// addresses, newest last.
class HiddenLinks {
  static const _most = 20;
  final _links = <String>[];

  List<String> get newestFirst => _links.reversed.toList();

  /// The arguments of an OSC 8: parameters, then the address, which may
  /// hold a `;` itself.
  void add(List<String> args) {
    if (args.length < 2) return;
    final link = webLink(args.sublist(1).join(';'));
    if (link == null) return;
    _links
      ..remove(link)
      ..add(link);
    if (_links.length > _most) _links.removeAt(0);
  }
}

/// [text] if it is the address of a web page, else null.
String? webLink(String text) {
  final uri = Uri.tryParse(text);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) return null;
  // Nothing a browser would show differently, or that breaks the list.
  return RegExp(r'^[\x21-\x7e]+$').hasMatch(text) ? text : null;
}

// What an address is made of (RFC 3986).
const _chars = r"A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%";
final _start = RegExp('https?://[$_chars]+', caseSensitive: false);
final _run = RegExp('[$_chars]+');

/// The web addresses in the last [rows] rows of [buffer], the lowest first.
///
/// One longer than its row goes on in the next one. The terminal knows this
/// for a shell's output, but not for programs that break the rows themselves
/// (Claude Code, and anything in a pane of zellij): there, an address that
/// ends at the right edge is joined with what the next row begins with, and
/// listed also as it stands, as that may be another word.
List<String> linksIn(Buffer buffer, {int rows = 500}) {
  final found = <String>[];
  void add(String text) {
    // Two in one: Markdown's [address](address), or 'address','address'.
    for (final part in text.split(RegExp(r"\]\(|',"))) {
      final m = _start.firstMatch(part);
      final link = m == null ? null : webLink(_trimmed(m[0]!));
      if (link != null && !found.contains(link)) found.add(link);
    }
  }

  final lines = buffer.lines;
  final row = <int, String>{};
  String cells(int y) => row[y] ??= _cells(lines[y]);
  // Pieces of an address already listed with the row it began in.
  final begun = <(int, int)>{};

  final links = <List<String>>[];
  for (var y = math.max(0, lines.length - rows); y < lines.length; y++) {
    for (final m in _start.allMatches(cells(y))) {
      if (begun.contains((y, m.start))) continue;
      final (left, right) = _pane(cells(y), m.start);
      var text = m[0]!;
      var sure = true; // so far, by the terminal's own word
      var whole = true; // the pieces fill their rows: nothing else on them
      var more = ''; // what the rows below add
      final asItStands = text;
      var end = m.end;
      for (var next = y + 1; next < lines.length; next++) {
        final line = cells(next);
        if (left == 0 && lines[next].isWrapped && end >= lines[next - 1].length) {
          final run = _run.matchAsPrefix(line);
          if (run == null) break;
          text += run[0]!;
          end = run.end;
          if (run.end < line.length) break;
          continue;
        }
        // At the edge of its pane, but for a margin.
        if (right - end > _margin || left >= line.length) break;
        final (l, r) = _pane(line, left);
        if (l != left || r != right) break;
        final inPane = line.substring(l, r);
        final indent = inPane.length - inPane.trimLeft().length;
        if (indent > _margin + 4) break;
        final run = _run.matchAsPrefix(inPane, indent);
        if (run == null || _start.matchAsPrefix(inPane, indent) != null) break;
        sure = false;
        whole = whole && inPane.substring(run.end).trim().isEmpty;
        text += run[0]!;
        more += run[0]!;
        begun.add((next, l + run.start));
        // The rows of one address all end in the same column.
        if (l + run.end != end) break;
      }
      links.add(sure
          ? [text]
          // A lone word below is more likely just that.
          : whole && (more.length > 12 || more.contains(RegExp(r'[0-9/=&%?_-]')))
              ? [text, asItStands]
              : [asItStands, text]);
    }
  }
  for (final l in links.reversed) {
    l.forEach(add);
  }
  return found;
}

/// The columns a program may leave free at the right of its text.
const _margin = 4;

/// One character for each column of [line]; what can't be in an address is a
/// space, but for the borders of panes.
String _cells(BufferLine line) {
  final out = StringBuffer();
  for (var x = 0; x < line.length; x++) {
    final c = line.getCodePoint(x);
    out.writeCharCode(c == 0x2502 || c == 0x2503 || c == 0x2551 // │ ┃ ║
        ? 0x2502
        : c > 0x20 && c < 0x7f
            ? c
            : c >= 0x80
                ? 0xb7 // a letter, just none of an address
                : 0x20);
  }
  return out.toString();
}

/// The pane of [row] that column [x] is in, between its borders.
(int, int) _pane(String row, int x) {
  final left = x == 0 ? 0 : row.lastIndexOf('│', x - 1) + 1;
  final right = row.indexOf('│', x);
  return (left, right < 0 ? row.length : right);
}

/// Without what ends the sentence around an address, or a bracket that was
/// opened before it.
String _trimmed(String link) {
  var end = link.length;
  while (end > 0) {
    final c = link[end - 1];
    if (".,;:!?'*_~".contains(c)) {
      end--;
      continue;
    }
    final open = c == ')' ? '(' : (c == ']' ? '[' : null);
    if (open == null) break;
    final text = link.substring(0, end);
    if (open.allMatches(text).length >= c.allMatches(text).length) break;
    end--;
  }
  return link.substring(0, end);
}
