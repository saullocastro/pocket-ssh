import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_ssh/services/copied_text.dart';
import 'package:xterm/xterm.dart';

// Rows as Claude Code writes them in zellij on a phone, 48 and 60 columns
// wide.
const _answer48 = '''
● The analysis finished without errors, and the
  buckling load of the cylinder now agrees with
  the reference within two percent. I changed
  three things on the way, which you may want to
  check first.

  - Shorter mesh near the edges, because the
    first mode was badly resolved there.
  - The solver now stops early.
  - A new option called
    tolerance-of-the-residual for the nonlinear
    part of the calculation:
    a. it is off by default
    b. you can turn it on with a flag in the
       configuration file of the project

  Run this to repeat it:

  cd /srv/work
  python3 run_study.py --case cylinder --modes
  20 --tolerance 1e-6 --out results
  ls results

  See
  https://example.org/reports/2026/cylinder/buck
  ling-of-thin-shells-with-imperfections.html
  for more. Shall I go on with the next one?
''';
const _answer60 = '''
● The analysis finished without errors, and the buckling
  load of the cylinder now agrees with the reference within
  two percent. I changed three things on the way, which you
  may want to check first.

  - Shorter mesh near the edges, because the first mode was
    badly resolved there.
  - The solver now stops early.
  - A new option called tolerance-of-the-residual for the
    nonlinear part of the calculation:
    a. it is off by default
    b. you can turn it on with a flag in the configuration
       file of the project

  Run this to repeat it:

  cd /srv/work
  python3 run_study.py --case cylinder --modes 20
  --tolerance 1e-6 --out results
  ls results

  See https://example.org/reports/2026/cylinder/buckling-of-
  thin-shells-with-imperfections.html for more. Shall I go
  on with the next one?
''';
const _answer = '''
The analysis finished without errors, and the buckling load of the cylinder now agrees with the reference within two percent. I changed three things on the way, which you may want to check first.

- Shorter mesh near the edges, because the first mode was badly resolved there.
- The solver now stops early.
- A new option called tolerance-of-the-residual for the nonlinear part of the calculation:
  a. it is off by default
  b. you can turn it on with a flag in the configuration file of the project

Run this to repeat it:

cd /srv/work
python3 run_study.py --case cylinder --modes 20 --tolerance 1e-6 --out results
ls results

See https://example.org/reports/2026/cylinder/buckling-of-thin-shells-with-imperfections.html for more. Shall I go on with the next one?''';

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

  Terminal rows(int columns, String text) => screen(columns, 60, text.replaceAll('\n', '\r\n'));

  test('an answer of Claude Code: whole paragraphs, points, commands and links', () {
    for (final (columns, text) in [(48, _answer48), (60, _answer60)]) {
      final t = rows(columns, text);
      final last = '\n'.allMatches(text).length - 1;
      expect(copied(t, 2, 0, columns, last), _answer);
      expect(copied(t, 0, 0, columns, last), '● $_answer');
      expect(copied(t, columns, last, 2, 0), _answer, reason: 'selected upwards');
      // In a pane with a frame.
      final framed = [for (final l in text.trimRight().split('\n')) '│${l.padRight(columns)}│'].join('\n');
      expect(copied(rows(columns + 2, framed), 3, 0, columns + 2, last), _answer);
      // As it is on screen.
      expect(textOf(t.buffer, BufferRangeLine(CellOffset(0, 0), CellOffset(columns, last)), asShown: true),
          text.trimRight());
    }
  });

  test('a part of it, from and to the middle of rows', () {
    final t = rows(48, _answer48);
    final at = _answer48.split('\n').indexWhere((l) => l.contains('--case'));
    expect(copied(t, 10, at, 16, at + 1), 'run_study.py --case cylinder --modes 20 --tolerance');
    expect(copied(t, 2, at - 1, 48, at + 2), _answer.split('\n').sublist(10, 13).join('\n'));
  });

  test('breaks that are not for want of room stay', () {
    // The next word would have had room; it is indented more, or less; it
    // begins a point; a rule.
    for (final text in [
      '  one two\n  three',
      '  one two three\n  five',
      '  one two three four\n    five six',
      '    one two three fo\n  five six',
      '  one two three four\n  - five six',
      '  one two three four\n  2. five six',
      '────────────────────\nfive',
      'one two three four\nfive',
      '  one two three four\n\n  five six',
      '  one two three fou;\n  five six',
    ]) {
      final margin = text.split('\n').where((l) => l.isNotEmpty).map((l) => l.length - l.trimLeft().length).reduce((a, b) => a < b ? a : b);
      expect(copied(rows(20, text), 0, 0, 20, '\n'.allMatches(text).length), [for (final l in text.split('\n')) l.isEmpty ? l : l.substring(margin)].join('\n'));
    }
  });

  test("a shell's command that zellij broke at the edge", () {
    const command = 'python3 run_study.py --modes 20';
    // In a word, after a blank, before one; a prompt that is a mark.
    for (final text in [
      r'$ python3 run_study.' '\npy --modes 20',
      '  \$ python3 run_study.\npy --modes 20',
      r'$ time python3 run_study.py' '\n--modes 20',
      r'$ python3 run_study.py' '\n --modes 20',
      '❯ python3 run_study.\npy --modes 20',
      '➜  work git:(main) python3 run_study.\npy --modes 20',
      'bash-5.2\$ python3 run_study.\npy --modes 20',
      'me@host ~/work> python3 run_study.\npy --modes 20',
      '(.venv) me@host:~/work\$ python3 run_study.\npy --modes 20',
    ]) {
      final columns = text.contains('time') ? 28 : text.indexOf('\n');
      final from = text.indexOf('python3');
      expect(copied(rows(columns, '\x1b[?1049h\x1b[H$text\nresult'), from, 0, columns, 2), '$command\nresult', reason: text);
      // The shell itself marks what it broke; this is a row that long.
      expect(copied(rows(columns, '$text\nresult'), from, 0, columns, 2), contains('\n${text.split('\n')[1]}\n'));
    }
    // Over three rows; and one that just fits, before the next prompt.
    expect(copied(rows(20, '\x1b[?1049h\x1b[H\$ python3 run_study.\npy --modes 20 --tol\n1e-6\nresult'), 2, 0, 20, 3),
        'python3 run_study.py --modes 20 --tol 1e-6\nresult');
    expect(copied(rows(20, '\x1b[?1049h\x1b[H\$ python3 run_study1\n\$ ls'), 2, 0, 20, 1), 'python3 run_study1\n\$ ls');
    final t = rows(20, '\x1b[?1049h\x1b[H────────────────────\nfive');
    expect(copied(t, 0, 0, 20, 1), '────────────────────\nfive');
  });

  test('code, commands, lists of files and tables keep their rows', () {
    for (final text in [
      // git diff --stat, and files one below the other
      'CHANGELOG.md  |  5 +\nCITATION.cff  |  2 +-\n.../en-US/changelogs/18.txt | 3 +',
      'lib/services/copied_text.dart\nlib/widgets/touch_terminal.dart\nthird_party/xterm/lib/src/core/reflow.dart',
      'lib/services/some/more/copied_text.dart\nlib/widgets/touch_terminal.dart',
      // code
      'y = compute(x)\nresults.append(normalise(y)[0:number_of])\nself.assertEqual(len(results),expected)\nreturn results',
      'self._a_long_name_of_groups.append(the_group)\nreturn group',
      'some_function(first_argument, second_argument,\ntype=int)',
      'final a = await something.that.is.long.enough;\nreturn a',
      'value = object_pairs_hook(pairs, of, things)\nvalue += 1',
      '.where((s) => s.isNotEmpty && s.length > 12)\n.join(x)',
      '// move a file from one location to another\nawait moveFile("file.txt", "renamed.txt");',
      '/// Whether the screen of it should stay lit\nbool screenShouldStayOn({',
      'closeAll(); // needed on some older phones\nfinal a = await something;',
      '// tell it that this is not to be kept any\ngive back the old value;',
      '-- the old rows are not needed any longer so\nDROP TABLE runs',
      '// Only what the other classes have to know of\npublic static final int',
      'red, // used for all of the errors there are\ngreen, // used for the rest',
      '-- Remove all the rows that are too old now\nDELETE FROM runs WHERE year < 2020;',
      // YAML and settings
      'image: registry.example.org/web:latest\nrestart: unless-stopped',
      'HOST=example.org\nDATABASE_URL=postgres://db.example.org/things\nTOKEN=abc',
      'image: registry.example.org/some/web:latest\nrestart: unless-stopped',
      // commands
      'sudo systemctl restart nginx\n/usr/local/bin/backup.sh --now',
      'git add -A && git commit -m "Fix the build"\ngit push origin main',
      'make install   # goes to /usr/local/bin here\nmake test',
      'build_it --all --now # goes to /usr/local/bin\nsomething else',
      'sudo apt-get update && sudo apt-get upgrade\nsudo apt-get install python3-venv',
      'cd /srv/work/project/analysis/2026/cylinder\npytest -x',
      'cd /srv/work/project/analysis/2026/cylinders_x\n./configure --prefix=/opt',
      'poetry run some_tool --with an_argument -x\npoetry build',
      'for f in *.csv; do run_it "\$f" out/of/there\ndone',
      'curl -X POST \\\nhttps://api.example.org/v1/items/create',
      'docker run --rm -it -v /srv/data:/data:ro \\\nimage',
      // columns
      'a cell of a table that is wide now | another1\nsomething else that is just as win | more',
      '-u, --unused            print unused things\n-v, --verbose           print all of them',
      '| a cell of a table that is wide | another |\n| b                                | more    |',
    ]) {
      expect(text.split('\n').every((l) => l.length <= 46), isTrue, reason: text);
      final wide = '  ${text.replaceAll('\n', '\n  ')}';
      expect(copied(rows(48, wide), 0, 0, 48, '\n'.allMatches(text).length), text);
      expect(copied(rows(48, '\x1b[?1049h\x1b[H$wide'), 0, 0, 48, '\n'.allMatches(text).length), text);
    }
    // Still one: a command that goes on.
    expect(copied(rows(48, '  cd /srv/work/of/this/project/and/its/parts &&\n  python3 run.py'), 0, 0, 48, 1),
        'cd /srv/work/of/this/project/and/its/parts && python3 run.py');
  });

  test('a long word that did not fit far from the edge, in prose', () {
    expect(copied(rows(48, "  put the key into the server's\n  ~/.ssh/authorized_keys and go on"), 0, 0, 48, 1),
        "put the key into the server's ~/.ssh/authorized_keys and go on");
  });

  test('a command with a link or an option that did not fit', () {
    expect(copied(rows(48, '  git clone\n  https://github.com/saullocastro/pocket-ssh.git\n  cd pocket-ssh'), 0, 0, 48, 2),
        'git clone https://github.com/saullocastro/pocket-ssh.git\ncd pocket-ssh');
    expect(copied(rows(48, '  npm install some-driver\n  --some_long_option_version=1.2.3'), 0, 0, 48, 1),
        'npm install some-driver --some_long_option_version=1.2.3');
  });

  test('options that did not fit, one after the other', () {
    expect(copied(rows(48, '  python3 run_study.py --case cylinder\n  --tolerance=1e-6 -x\n  --another-long-option-name-here=890'), 0, 0, 48, 2),
        'python3 run_study.py --case cylinder --tolerance=1e-6 -x --another-long-option-name-here=890');
  });

  test('a link or path is one again wherever it was broken', () {
    const link = 'https://github.com/some-organisation/plus_plugins/commit/f0da4b919cec/make/ls/changes.html';
    for (final before in ['', 'See ', 'cp -r ']) {
      for (var columns = 30; columns < 80; columns++) {
        // As Claude Code breaks it: from the row it is in, or from a new one.
        final all = '$before$link';
        final parts = [for (var i = 0; i < all.length; i += columns - 2) all.substring(i, i + columns - 2 < all.length ? i + columns - 2 : all.length)];
        expect(copied(rows(columns, [for (final p in parts) '  $p'].join('\n')), 0, 0, columns, parts.length - 1), all, reason: '$columns');
      }
    }
  });

  test('a comment that goes on', () {
    expect(copied(rows(48, '  // setting depth:Infinity tells it to keep on\n  walking for ever'), 0, 0, 48, 1),
        '// setting depth:Infinity tells it to keep on walking for ever');
  });

  test('the name of a function in prose', () {
    expect(copied(rows(30, '  the text of that comes from\n  textOf() and is joined'), 0, 0, 30, 1),
        'the text of that comes from textOf() and is joined');
  });

  test('what programs write from edge to edge in zellij is not joined', () {
    final rule = '=' * 10;
    for (final text in [
      '$rule test session $rule\nplatform linux -- Python',
      'commit 0123456789012345678901234567890\nAuthor: someone',
      '-rw-r--r-- 1 me me 1234 May 1 a_file_x\ndrwxr-xr-x 5 me me 96 May 1 b',
    ]) {
      for (final spare in [0, 1]) {
        final columns = text.indexOf('\n') + spare;
        expect(copied(rows(columns, '\x1b[?1049h\x1b[H$text'), 0, 0, columns, 1), text);
      }
    }
  });

  test("Claude Code's input, which has a hard blank after its mark", () {
    expect(copied(rows(20, '❯\u00a0one two three four\n  five six'), 2, 0, 20, 1), 'one two three four five six');
  });

  test('a selection that only touches the margin of a row', () {
    final t = rows(20, '  one two three four\n  five six');
    expect(copied(t, 0, 0, 1, 1), 'one two three four');
    expect(copied(t, 20, 0, 8, 1), 'five s');
  });

  test('letters without blanks between words', () {
    expect(copied(rows(12, '  図表図表図\n  表図表'), 0, 0, 12, 1), '図表図表図表図表');
    expect(copied(rows(13, '  図表図表図\n  表図表'), 0, 0, 13, 1), '図表図表図表図表');
    // Not so for long words that end a column before the edge.
    expect(copied(rows(15, '  one verylong\n  another1'), 0, 0, 15, 1), 'one verylong another1');
    expect(copied(rows(40, '  设置有问题，请告诉我 了\n  configuration-file-name.yaml'), 0, 0, 40, 1), '设置有问题，请告诉我 了 configuration-file-name.yaml');
    // Korean has blanks.
    expect(copied(rows(13, '  한국 한국\n  한국'), 0, 0, 13, 1), '한국 한국 한국');
  });
}
