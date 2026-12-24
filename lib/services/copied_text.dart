import 'dart:convert';
import 'dart:math' as math;

import 'package:xterm/xterm.dart';

/// The text of [range], to be copied: without the blanks at the end of each
/// row and without the frame of a pane (zellij) that fills the screen.
///
/// Programs such as Claude Code break their text into rows themselves, and
/// put a margin before each. Unless [asShown], a row that ended only for want
/// of room is joined with the next again, and that margin is left out; other
/// breaks stay (paragraphs, lists, one command after another).
String textOf(Buffer buffer, BufferRange range, {bool asShown = false}) {
  final segments = range.normalized.toSegments().where((s) => s.line >= 0 && s.line < buffer.lines.length).toList();
  if (segments.isEmpty) return '';
  final framed = segments.every((s) => _framed(buffer.lines[s.line]));
  final rows = [for (final s in segments) _Row(buffer, s.line, framed ? 1 : 0)];
  final margin = asShown ? 0 : _margin(rows);

  final out = StringBuffer();
  for (final (i, s) in segments.indexed) {
    final row = rows[i];
    final next = i + 1 < rows.length ? rows[i + 1] : null;
    // What a row before this one was joined with begins after its indent.
    final glue = i > 0 && !asShown ? rows[i - 1].glue(row) : null;
    var from = math.max(s.start ?? 0, row.left);
    if (glue != null) {
      out.write(glue);
      from = math.max(from, row.left + row.indent);
    } else if (!row.wrapped || i == 0) {
      from = math.max(from, row.left + math.min(margin, row.indent));
    }
    // The second half of a wide letter that ended the row above.
    if (from == 0 && row.wrapped && s.line > 0) {
      final above = buffer.lines[s.line - 1];
      if (row.line.getCodePoint(0) == 0 && above.getWidth(above.length - 1) == 2) from = 1;
    }
    var to = math.min(s.end ?? row.line.length, row.right);
    // The terminal broke this row for want of room: it goes on in the next.
    final goesOn = next != null && next.wrapped;
    // A wide letter that didn't fit left the last cell empty.
    if (goesOn && to == row.line.length && to > 1 && row.line.getCodePoint(to - 1) == 0 && row.line.getWidth(to - 2) != 2) {
      if (next.line.getWidth(0) == 2) to--;
    }
    final text = _text(row.line, from, to);
    out.write(goesOn ? text : text.trimRight());
    if (next == null || goesOn) continue;
    if (asShown || row.glue(next) == null) out.write('\n');
  }
  return out.toString();
}

/// The columns that are free before all of [rows], but for the mark before
/// the first (Claude Code's ●, or the prompt's ❯).
int _margin(List<_Row> rows) {
  int? margin;
  for (final (i, r) in rows.indexed) {
    if (r.end == 0 || r.wrapped) continue;
    final free = i == 0 && _marks.contains(r.text[r.indent]) ? r.textIndent : r.indent;
    margin = math.min(margin ?? free, free);
  }
  return margin ?? 0;
}

const _marks = '●⏺❯>';

/// What begins a point of a list, or a line that is drawn: never the rest of
/// the row above.
final _bullet = RegExp(r'(?:[-*+•◦▪‣●⏺○✻✽✶✳✢·⎿❯>#✓✔✗✘☐☒☑▎▌│┃|├└╭╰┌─━═]|[0-9]{1,3}[.)]|[a-zA-Z][.)])(?= |$)');

/// A row of the screen: what is in it from [left] to [right], its pane.
class _Row {
  _Row(Buffer buffer, int y, this.left) : line = buffer.lines[y], fullScreen = buffer.isAltBuffer {
    right = line.length - left;
    wrapped = left == 0 && line.isWrapped;
    // One character for each column, so that lengths are columns.
    final cells = StringBuffer();
    for (var x = left; x < right; x++) {
      final c = line.getCodePoint(x);
      if (c != 0) {
        cells.write(c > 0xffff ? '\ufffd' : String.fromCharCode(c));
      } else {
        cells.write(x > left && line.getWidth(x - 1) == 2 ? _half : ' ');
      }
    }
    text = cells.toString().trimRight();
    end = text.length;
    indent = end - text.trimLeft().length;
    final bullet = _bullet.matchAsPrefix(text, indent);
    begins = bullet != null;
    var start = bullet?.end ?? indent;
    while (start < end && text[start] == ' ') {
      start++;
    }
    textIndent = start;
  }

  static const _half = '\u200b';

  final BufferLine line;

  /// In a full-screen program, such as zellij.
  final bool fullScreen;
  final int left;
  late final int right;
  late final bool wrapped;
  late final String text;

  /// Where the text ends, and where it begins, with and after its bullet.
  late final int end, indent, textIndent;
  late final bool begins;

  int get width => right - left;
  int get lastWord => end - (text.lastIndexOf(' ') + 1);
  int get firstWord {
    final space = text.indexOf(' ', indent);
    return (space < 0 ? end : space) - indent;
  }

  /// What was between the end of this row and [next] before a program broke
  /// them apart for want of room; null if the break is one of the text.
  String? glue(_Row next) {
    if (end == 0 || next.end == 0 || next.wrapped) return null;
    if (next.indent == 0 || (next.indent == 1 && textIndent != 1)) {
      // zellij breaks a shell's rows like a terminal: right at the edge, be
      // it in a word, or before or after a blank. (A shell outside of it has
      // its rows marked as wrapped.)
      if (!fullScreen || next.begins || '─━═'.contains(text[end - 1])) return null;
      if (next.indent == 1) return end == width ? ' ' : null;
      return end == width ? '' : (end == width - 1 ? ' ' : null);
    }
    if (next.begins || next.indent != textIndent || end == textIndent) return null;
    // Code: a statement ends here.
    if (';{}'.contains(text[end - 1])) return null;
    // The next word would have had room.
    if (end + 1 + next.firstWord <= width) return null;
    // Only a word too long for any row is broken itself, such as a link; or
    // Chinese, which has no blanks, and leaves a column if a letter needs two.
    final full = end == width || (end == width - 1 && next.text.startsWith(_half, next.indent + 1));
    return full && lastWord + next.firstWord > width - next.indent ? '' : ' ';
  }
}

/// Its first and last columns are the frame of a pane.
bool _framed(BufferLine line) =>
    line.length > 2 && _frame.contains(line.getCodePoint(0)) && _frame.contains(line.getCodePoint(line.length - 1));

final _frame = '│┃║┌┐└┘╭╮╰╯┏┓┗┛'.runes.toSet();

String _text(BufferLine line, int from, int to) {
  final out = StringBuffer();
  for (var x = from; x < to && x < line.length; x++) {
    final c = line.getCodePoint(x);
    if (c != 0) {
      out.writeCharCode(c);
    } else if (x == 0 || line.getWidth(x - 1) != 2) {
      out.write(' '); // never written: a program moved the cursor over it
    }
  }
  return out.toString();
}

/// The text a program on the server hands over to be copied (OSC 52), as
/// zellij, tmux and vim do with what is selected in them. Null if [args] is
/// anything else, above all a question for what the clipboard holds: that
/// never leaves the phone.
String? copiedByProgram(List<String> args) {
  if (args.length != 2 || args[1].length > 4 << 20) return null;
  try {
    final data = args[1].replaceAll(RegExp(r'\s'), '');
    final text = utf8.decode(base64.decode(base64.normalize(data)), allowMalformed: true);
    return text.isEmpty ? null : text;
  } on FormatException {
    return null;
  }
}

/// The beginning of [text] in one line, to show what was copied.
String beginningOf(String text, {int most = 40}) {
  final line = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  return line.runes.length <= most ? line : '${String.fromCharCodes(line.runes.take(most)).trimRight()}…';
}
