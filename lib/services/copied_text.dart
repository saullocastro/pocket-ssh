import 'dart:convert';

import 'package:xterm/xterm.dart';

/// The text of [range], to be copied: as it is on screen, without the blanks
/// at the end of each row and without the frame of a pane (zellij) that
/// fills the screen.
String textOf(Buffer buffer, BufferRange range) {
  final rows = range.normalized.toSegments().where((s) => s.line >= 0 && s.line < buffer.lines.length).toList();
  final framed = rows.every((s) => _framed(buffer.lines[s.line]));
  final out = StringBuffer();
  for (final (i, s) in rows.indexed) {
    final line = buffer.lines[s.line];
    var from = s.start ?? 0;
    var to = s.end ?? line.length;
    if (framed) {
      if (from < 1) from = 1;
      if (to > line.length - 1) to = line.length - 1;
    }
    // The second half of a wide letter that ended the row above.
    if (from == 0 && line.isWrapped && s.line > 0) {
      final above = buffer.lines[s.line - 1];
      if (line.getCodePoint(0) == 0 && above.getWidth(above.length - 1) == 2) from = 1;
    }
    // The terminal broke this row for want of room: it goes on in the next.
    final goesOn = i + 1 < rows.length && buffer.lines[rows[i + 1].line].isWrapped;
    // A wide letter that didn't fit left the last cell empty.
    if (goesOn && to == line.length && to > 1 && line.getCodePoint(to - 1) == 0 && line.getWidth(to - 2) != 2) {
      if (buffer.lines[rows[i + 1].line].getWidth(0) == 2) to--;
    }
    final text = _row(line, from, to);
    out.write(goesOn ? text : text.trimRight());
    if (i + 1 < rows.length && !goesOn) out.write('\n');
  }
  return out.toString();
}

/// Its first and last columns are the frame of a pane.
bool _framed(BufferLine line) =>
    line.length > 2 && _frame.contains(line.getCodePoint(0)) && _frame.contains(line.getCodePoint(line.length - 1));

final _frame = '│┃║┌┐└┘╭╮╰╯┏┓┗┛'.runes.toSet();

String _row(BufferLine line, int from, int to) {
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
