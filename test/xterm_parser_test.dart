import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/core.dart';
import 'package:xterm/xterm.dart';

/// The visible text of the terminal, one string per line, trailing blanks
/// removed.
List<String> screen(Terminal t) => [
      for (var i = 0; i < t.buffer.lines.length; i++)
        t.buffer.lines[i].toString().trimRight(),
    ];

Terminal written(List<String> chunks) {
  final t = Terminal();
  chunks.forEach(t.write);
  return t;
}

void main() {
  // zellij sends this to the terminal it runs in, for an outer zellij; the
  // payload is the session name. It must not show on the screen.
  const zellijFrame =
      '\x1bP26661nChUKEGRpbGlnZW50LXBldHVuaWESAQE=\x1b\\';

  test("zellij's nested-session frame (a DCS string) is not printed", () {
    final t = written(['ab', zellijFrame, 'cd']);
    expect(screen(t).first, 'abcd');
  });

  test('a DCS string split across network packets is not printed', () {
    final t = written([
      'ab\x1bP2666',
      '1nChUKEGRpbGlnZW50',
      'LXBldHVuaWESAQE=\x1b',
      '\\cd',
    ]);
    expect(screen(t).first, 'abcd');
  });

  test('APC, PM and SOS strings are not printed', () {
    final t = written(['a\x1b_Gi=1;x\x1b\\b\x1b^pm\x1b\\c\x1bXsos\x1b\\d']);
    expect(screen(t).first, 'abcd');
  });

  test('an interrupted string does not hide what follows it', () {
    // An ESC that does not start ST ends the string and begins a new
    // sequence, here a colour change; CAN and SUB cancel a string.
    final t = written(['a\x1bPjunk\x1b[31mb', '\x1bPjunk\x18c\x1b_junk\x1ad']);
    expect(screen(t).first, 'abcd');
    final line = t.buffer.lines[0];
    expect(line.getForeground(1), CellColor.named | NamedColor.red, reason: 'the colour change after the string was read');
    expect(line.getForeground(0), CellColor.normal, reason: 'before it');
  });

  test('an ESC right after ESC in a string starts the next sequence', () {
    // As in the VT500 state machine: the second ESC begins the colour change
    // (a raw tmux passthrough doubles its ESCs like this).
    final t = written(['a\x1bPjunk\x1b\x1b[31mb']);
    expect(screen(t).first, 'ab');
    expect(t.buffer.lines[0].getForeground(1), CellColor.named | NamedColor.red);
  });

  test('a large image in small packets is skipped quickly', () {
    // A 4 MB Sixel image arriving in 1 KB packets. Reading the whole string
    // again with each packet took about 45 s; skipping takes well under one.
    final t = Terminal();
    final chunk = '#0;2;0;0;0#0!1000~-'.padRight(1024, '~');
    final watch = Stopwatch()..start();
    t.write('a\x1bPq');
    for (var i = 0; i < 4096; i++) {
      t.write(chunk);
    }
    t.write('\x1b\\b');
    watch.stop();
    expect(screen(t).first, 'ab');
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('an ESC held back at the end of a packet is read with the next one', () {
    final t = written(['a\x1bPjunk\x1b', '[31mb\x1b[0m\x1bPjunk\x1b', '\x1b[31mc']);
    expect(screen(t).first, 'abc');
    expect(t.buffer.lines[0].getForeground(1), CellColor.named | NamedColor.red);
    expect(t.buffer.lines[0].getForeground(2), CellColor.named | NamedColor.red);
  });

  test('a sequence cut off with its connection does not eat what is written next', () {
    for (final cut in ['\x1b', '\x1b[3', '\x1b]0;tit', '\x1bP26661nChUK', '\x1bPjunk\x1b']) {
      final t = written(['a$cut']);
      t.cancelSequence();
      t.write('\r\n\x1b[31mclosed');
      expect(screen(t).take(2), ['a', 'closed'], reason: 'after ${cut.replaceAll('\x1b', 'ESC ')}');
      expect(t.buffer.lines[1].getForeground(0), CellColor.named | NamedColor.red);
    }
  });

  test('wide letters are broken anew for any width', () {
    for (var from = 4; from < 40; from++) {
      for (var to = 4; to < 40; to++) {
        final t = Terminal(maxLines: 1000)..resize(from, 6)..write('a${'図表' * 30}\r\nnext');
        expect(() => t.resize(to, 6), returnsNormally, reason: '$from -> $to');
        var letters = 0;
        for (var y = 0; y < t.buffer.lines.length; y++) {
          for (var x = 0; x < to; x++) {
            if (t.buffer.lines[y].getWidth(x) == 2) letters++;
          }
        }
        expect(letters, 60, reason: '$from -> $to');
      }
    }
  });

  test('the scrollback stays in order when the width changes once it is full', () {
    for (final (from, to) in [(100, 48), (48, 100), (10, 4), (4, 10)]) {
      final t = Terminal(maxLines: 200)..resize(from, 6);
      for (var i = 1; i <= 330; i++) {
        t.write('row $i\r\n');
      }
      t.resize(to, 6);
      t.write('end\r\n');
      t.resize(from, 6);
      final text = t.buffer.getText();
      final numbers = [for (final m in RegExp(r'row ?(\d+)').allMatches(text.replaceAll('\n', ''))) int.parse(m[1]!)];
      expect(numbers.length, greaterThan(60), reason: '$from -> $to');
      expect(numbers.last, 330);
      for (var i = 1; i < numbers.length; i++) {
        expect(numbers[i], numbers[i - 1] + 1, reason: '$from -> $to');
      }
    }
  });

  test('rows know their places after the scrollback was cleared', () {
    for (final lines in [25, 400]) {
      final t = Terminal(maxLines: 200)..resize(48, 10);
      for (var i = 0; i < lines; i++) {
        t.write('old $i\r\n');
      }
      final gone = t.buffer.createAnchor(0, 0);
      t.write('\x1b[H\x1b[2J\x1b[3J'); // what `clear` sends
      expect(gone.attached, isFalse);
      for (var i = 0; i < 300; i++) {
        t.write('new $i\r\n');
        for (var y = 0; y < t.buffer.lines.length; y++) {
          expect(t.buffer.lines[y].index, y, reason: '$lines rows, then $i');
        }
      }
    }
  });

  test('rows that a program scrolls within the screen keep their places', () {
    for (final start in ['\x1b[?1049h', '', '\x1b[?1049h\x1b[3;7r', '\x1b[3;7r']) {
      for (final (scroll, by) in [
        ('\x1b[10;1H\n', 0), ('\x1b[7;1H\n', 0), ('\x1b[2S', 2), ('\x1b[2T', -2), ('\x1b[1;1H\x1bM', 0), ('\x1b[3;1H\x1bM', 0), //
        ('\x1b[4;1H\x1b[2M', 0), ('\x1b[4;1H\x1b[2L', 0), ('\x1b[4;1H\x1b[20M', 0), ('\x1b[20S', 0),
      ]) {
        final t = Terminal(maxLines: 100)..resize(20, 10)..write(start);
        for (var y = 1; y <= 10; y++) {
          t.write('\x1b[$y;1Hrow $y');
        }
        final b = t.buffer;
        final anchor = b.createAnchor(0, 4); // row 5
        for (var n = 0; n < 3; n++) {
          t.write(scroll);
          for (var y = 0; y < b.lines.length; y++) {
            expect(b.lines[y].attached, isTrue, reason: '$start$scroll: row $y'.replaceAll('\x1b', 'ESC'));
            expect(b.lines[y].index, y);
          }
          // Row 5 is where its anchor says, or gone.
          final at = [for (var y = 0; y < b.lines.length; y++) if (b.lines[y].getText().trim() == 'row 5') y];
          expect(anchor.attached ? [anchor.offset.y] : <int>[], at, reason: '$start$scroll'.replaceAll('\x1b', 'ESC'));
          if (n == 0 && by != 0) expect(at, [4 - by]);
        }
      }
    }
  });
}
