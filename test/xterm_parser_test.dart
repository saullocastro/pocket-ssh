import 'package:flutter_test/flutter_test.dart';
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

  test('a broken string does not hide what follows it', () {
    // An ESC that does not start ST ends the string and begins a new
    // sequence (here a colour change); CAN cancels a string.
    final t = written(['a\x1bPjunk\x1b[31mb', '\x1bPjunk\x18c']);
    expect(screen(t).first, 'abc');
  });
}
