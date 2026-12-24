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
  final glues = [for (var i = 0; i + 1 < rows.length; i++) asShown ? null : rows[i].glue(rows[i + 1])];

  final out = StringBuffer();
  for (final (i, s) in segments.indexed) {
    final row = rows[i];
    final next = i + 1 < rows.length ? rows[i + 1] : null;
    // What a row before this one was joined with begins after its indent.
    final glue = i > 0 ? glues[i - 1] : null;
    var from = math.max(s.start ?? 0, row.left);
    if (glue != null) {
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
    if (glue != null && out.isNotEmpty && text.trim().isNotEmpty) out.write(glue);
    out.write(goesOn ? text : text.trimRight());
    if (next == null || goesOn) continue;
    if (glues[i] == null) out.write('\n');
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
  _Row(Buffer buffer, int y, this.left)
    : line = buffer.lines[y],
      right = buffer.lines[y].length - left,
      wrapped = left == 0 && buffer.lines[y].isWrapped,
      fullScreen = buffer.isAltBuffer;

  static const _half = '\u200b';

  final BufferLine line;

  /// In a full-screen program, such as zellij.
  final bool fullScreen;
  final int left, right;
  final bool wrapped;

  /// One character for each column, so that lengths are columns.
  late final String text = () {
    final cells = StringBuffer();
    for (var x = left; x < right; x++) {
      final c = line.getCodePoint(x);
      if (c != 0) {
        cells.write(c > 0xffff ? '\ufffd' : (c == 0xa0 ? ' ' : String.fromCharCode(c)));
      } else {
        cells.write(x > left && line.getWidth(x - 1) == 2 ? _half : ' ');
      }
    }
    return cells.toString().trimRight();
  }();

  /// Where the text ends, and where it begins, with and after its bullet.
  late final int end = text.length;
  late final int indent = end - text.trimLeft().length;
  late final Match? _point = _bullet.matchAsPrefix(text, indent);
  late final int textIndent = () {
    var start = _point?.end ?? indent;
    while (start < end && text[start] == ' ') {
      start++;
    }
    return start;
  }();
  bool get begins => _point != null;
  late final String words = text.substring(textIndent);

  int get width => right - left;
  int get lastWord => end - (text.lastIndexOf(' ') + 1);
  String get firstWord => words.split(' ').first;

  /// A shell's prompt with a command, or (see [glue]) the rest of one.
  late bool command = _prompt.hasMatch(text);

  /// What was between the end of this row and [next] before a program broke
  /// them apart for want of room; null if the break is one of the text.
  ///
  /// The screen doesn't say, so this is a judgement. If in doubt the break
  /// stays: two commands made one do harm, a break too many is only seen.
  String? glue(_Row next) {
    if (end == 0 || next.end == 0 || next.wrapped) return null;
    if (next.indent == 0 || (next.indent == 1 && textIndent != 1)) {
      // zellij breaks a shell's rows like a terminal: right at the edge, be
      // it in a word, or before or after a blank. (A shell outside of it has
      // its rows marked as wrapped.) Only a command is known to go on: what
      // programs write may just be that long.
      if (!fullScreen || !command || next.begins || next.command) return null;
      final glue = end == width ? ' ' * next.indent : (end == width - 1 && next.indent == 0 ? ' ' : null);
      if (glue != null) next.command = true;
      return glue;
    }
    if (next.begins || next.indent != textIndent || end == textIndent) return null;
    final first = next.firstWord.length;
    // The next word would have had room.
    if (end + 1 + first <= width) return null;
    // A word too long for any row, such as a link, begins a row of its own.
    final long = next.end == width && first == width - next.indent;
    // Far from the edge, only a long word of prose is a reason to break.
    // Only a word too long for any row is broken itself, such as a link; or
    // Chinese, which has no blanks, and leaves a column if a letter needs two.
    final full = end == width || (end == width - 1 && next.text.startsWith(_half, next.indent + 1));
    final broken = full && lastWord + first > width - next.indent && !''')"';,'''.contains(text[end - 1]);
    if (!long && !broken) {
      // Far from the edge, only a long word in prose is a reason to break.
      // So is a command's option.
      if (width - end > width ~/ 4 && !_isProse && !(_option.hasMatch(next.words) && (_shell.hasMatch(words) || _option.hasMatch(words)))) {
        return null;
      }
      if (!words.contains(' ') && !next.words.contains(' ')) return null;
    }
    if (_apart(next, broken: broken)) return null;
    // Not a row that begins with a slash: links and paths are often broken there.
    if (broken && _shell.hasMatch(next.words) && !_slash.hasMatch(next.words)) return null;
    return broken ? '' : ' ';
  }

  bool get _isProse {
    final all = words.split(' ');
    return all.length > (words.contains(_half) ? 1 : 2) && !_shell.hasMatch(words) && all.where(_prose.hasMatch).length * 5 >= all.length * 4;
  }

  /// Whether this and [next] look like two lines of code, commands, a table
  /// or a list of files.
  bool _apart(_Row next, {required bool broken}) {
    // The end of a statement, or of a row that says itself that it goes on.
    if (r';{}\'.contains(text[end - 1])) return true;
    if (words.contains(' # ')) return true;
    if (_comment.hasMatch(words) && (!next._isProse || _notComment.hasMatch(next.words))) return true;
    if (!_isProse && (_statement.hasMatch(next.words) || next.firstWord == words.split(' ').first)) return true;
    if (words.contains(';') && _closing.hasMatch(next.words)) return true;
    if (_entry.hasMatch(words) && _entry.hasMatch(next.words)) return true;
    if (_argument.hasMatch(next.words) && words.endsWith(',')) return true;
    if (_keyword.hasMatch(next.words) && _codeEnd.hasMatch(words)) return true;
    // Columns.
    if (words.contains('  ') && next.words.contains('  ')) return true;
    if (_shell.hasMatch(words) &&
        _shell.hasMatch(next.words) &&
        !_goesOn.hasMatch(words) &&
        !(broken && _slash.hasMatch(next.words))) {
      return true;
    }
    for (var x = text.indexOf(_bar); x >= 0; x = text.indexOf(_bar, x + 1)) {
      if (x < next.end && text[x] == next.text[x]) return true;
    }
    return false;
  }
}

final _bar = RegExp('[|│]');

/// `$ command`, `user@host:~/work$ command`, `(env) [me@host work]$ command`.
final _prompt = RegExp(
  r'^\s*(?:(?:(?=\S*[@~/:\[(])\S[^$#%❯➜]{0,60}?|\w{2,4}-[\d.]+)?[$#%❯➜]|>|\S+@\S+ \S+>) +\S',
);

final _prose = RegExp(r"""^["'“‘(]?[\p{L}\p{M}\d\u200b，。、；：！？（）「」《》]+(?:['’-][\p{L}\p{M}\d\u200b]+)*[.,;:!?)"'”’]*$""", unicode: true);

/// `x = 1`, `a.b[0] += 2`, `call(…`, `.call(…`.
final _statement = RegExp(r'^\.{0,2}(?:[\w.$]+(?:\[[^\]]*\])? (?:[-+*/|&:]?=|=>|->) |(?:[A-Za-z_$][\w$]*\.)*[A-Za-z_$][\w$]*\()');

final _slash = RegExp(r'^/');
final _comment = RegExp(r'^(?:///?|--) |[;,{})] // ');

/// Below a comment: `SELECT …`, `…;`, `… // …`, `public static …`.
final _notComment = RegExp(r'^[A-Z]{2,}\b|;$| // |^(?:public|private|protected|static|final|const|export|import|return) ');
final _option = RegExp(r'^--?[A-Za-z]');
final _closing = RegExp(r'^(?:done|fi|esac)(?:$|[ ;|])');
final _argument = RegExp(r'^\w+=');
final _keyword = RegExp(r'^(?:(?:return|raise|throw|continue|break|exit|assert|sleep|fi|done|esac|yield)\b|(?:if|while) \[)');
final _codeEnd = RegExp(r'''[)\]"'\d]$''');

/// `KEY=value` or `key: value`.
final _entry = RegExp(r'^\w[\w.-]*(?:=|: )');

final _shell = RegExp(
  r'^(?:sudo |time |nohup )?(?:apt|apt-get|awk|bash|brew|cargo|cat|cd|chmod|chown|cmake|conda|cp|curl|docker|echo|export|find|flutter|gh|git|grep|kill|'
  r'kubectl|ln|ls|make|mkdir|module|mv|node|npm|npx|pip3?|pixi|podman|pytest|python3?|qsub|rm|rsync|sbatch|scp|sed|sh|source|squeue|ssh|'
  r'srun|systemctl|tail|tar|tmux|touch|uv|wget|zellij|\./\S+|/\S+)(?: |$)',
);

/// A command that needs the next word.
final _goesOn = RegExp(r'(?:&&|\|\|?|\b(?:sudo|time|nohup|exec|xargs|and|or|the|to|with|a))$');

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
