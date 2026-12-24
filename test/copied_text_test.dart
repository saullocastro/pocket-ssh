import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_ssh/services/copied_text.dart';
import 'package:xterm/xterm.dart';

void main() {
  Terminal screen(int columns, int rows, String text) => Terminal()
    ..resize(columns, rows)
    ..write(text);

  String copied(Terminal t, int x1, int y1, int x2, int y2) =>
      textOf(t.buffer, BufferRangeLine(CellOffset(x1, y1), CellOffset(x2, y2)));

  test('gaps a program jumps over are blanks; those at the end of a row are not copied', () {
    final t = screen(20, 5, 'hello\x1b[1Cworld   \r\n\r\n  \x1b[2Cindented\r\nend');
    expect(copied(t, 0, 0, 20, 0), 'hello world');
    expect(copied(t, 6, 0, 3, 3), 'world\n\n    indented\nend');
    expect(copied(t, 3, 3, 6, 0), 'world\n\n    indented\nend', reason: 'selected upwards');
  });

  test('a row the terminal broke is one line, with the blank at the break', () {
    final t = screen(10, 5, 'echo 1234 and so on\r\nnext');
    expect(copied(t, 0, 0, 10, 2), 'echo 1234 and so on\nnext');
  });

  test('wide letters', () {
    final t = screen(12, 3, '図表 a\r\n');
    expect(copied(t, 0, 0, 12, 0), '図表 a');
    // Broken by the terminal in the middle of the second.
    expect(copied(screen(5, 4, '図表図表a'), 0, 0, 5, 1), '図表図表a');
    // Broken anew for another width.
    for (final width in [5, 7]) {
      final t = screen(8, 4, '図表図表a図表')..resize(width, 4);
      expect(copied(t, 0, 0, width, 2), startsWith('図表図表a図表'), reason: '$width');
    }
    // Not one: a blank row goes on in the next.
    expect(copied(screen(5, 4, 'abcde\x1b[1;5H fg\x1b[2;1H\x1b[1X'), 0, 0, 5, 1), 'abcd  g');
  });

  test("the frame of a pane that fills the screen is not copied; a table's lines are", () {
    final t = screen(12, 5, '┌ Pane ────┐\r\n│one       │\r\n│  a │ b   │\r\n└──────────┘');
    expect(copied(t, 1, 1, 12, 2), 'one\n  a │ b');
    expect(copied(t, 1, 1, 8, 1), 'one');
    final u = screen(12, 5, '│ a │ b │\r\n│ c │ d │\r\n');
    expect(copied(u, 0, 0, 12, 1), '│ a │ b │\n│ c │ d │');
  });

  test('text handed over by a program (OSC 52)', () {
    String b(String s) => base64.encode(utf8.encode(s));
    expect(copiedByProgram(['c', b('hello wörld\n2')]), 'hello wörld\n2');
    expect(copiedByProgram(['', b('tmux')]), 'tmux');
    expect(copiedByProgram(['c', b('ab').replaceAll('=', '')]), 'ab', reason: 'without the padding');
    // zellij sends an empty one for an empty selection; "?" asks for the
    // clipboard.
    for (final no in [
      ['c', ''],
      ['c', '?'],
      ['c'],
      ['c', '!!'],
      ['c', 'a'],
      ['c', 'aGk=', 'x'],
      ['c', 'A' * (5 << 20)],
    ]) {
      expect(copiedByProgram(no), isNull, reason: '${no.length} ${no.last.length}');
    }
  });

  test('the beginning, to show', () {
    expect(beginningOf('  one\n   two '), 'one two');
    expect(beginningOf('x' * 50), '${'x' * 40}…');
  });
}
