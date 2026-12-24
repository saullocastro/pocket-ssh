import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_ssh/services/attachments.dart';
import 'package:pocket_ssh/services/links.dart';
import 'package:xterm/xterm.dart';

Terminal screen(int columns, int rows, String text) => Terminal()
  ..resize(columns, rows)
  ..write(text);

void main() {
  test('links are found as they stand in a sentence, the lowest first', () {
    final t = screen(80, 10, 'See https://example.org/a_(b)?x=1#top.\r\n(also http://10.0.0.5:8080/run), ftp://no.example\r\n');
    expect(linksIn(t.buffer), ['http://10.0.0.5:8080/run', 'https://example.org/a_(b)?x=1#top']);
  });

  test('each link is listed once', () {
    final t = screen(80, 10, 'https://a.example/x https://a.example/x\r\nhttps://a.example/x\r\n');
    expect(linksIn(t.buffer), ['https://a.example/x']);
  });

  test("a shell's long link is joined where the terminal broke it, and only there", () {
    final link = 'https://example.org/${'abcdefghij' * 5}';
    final t = screen(30, 10, '$link\r\nnext\r\n');
    expect(linksIn(t.buffer), [link]);
    // One that just fits its row, and a new line.
    final fits = 'https://example.org/${'z' * 10}';
    expect(linksIn(screen(30, 10, '$fits\r\n\r\n').buffer), [fits]);
  });

  test('a link a program broke over the rows of its pane is joined', () {
    // Two panes side by side, the text indented, as Claude Code in zellij.
    const link = 'https://claude.example/oauth?code=true&client_id=1234567&scope=a+b&state=xyz';
    final pieces = [for (var i = 0; i < link.length; i += 34) link.substring(i, (i + 34).clamp(0, link.length))];
    final rows = [
      '│ Open this:${' ' * 26}│ other         │',
      for (final p in pieces) '│  ${p.padRight(35)}│ text http://x │',
    ];
    final t = screen(55, 12, '\x1b[?1049h${rows.join('\r\n')}');
    final found = linksIn(t.buffer);
    expect(found.where((l) => l.startsWith('https')).first, link);
    expect(found, contains('http://x'));
    expect(found.where((l) => l.startsWith('https')).toList(), [link, pieces.first], reason: 'and as it stands');
  });

  test('a link that ends at the edge by chance comes before what it might go on with', () {
    final t = screen(30, 10, '\x1b[?1049hhttps://example.org/abcdefghij\r\nand then some words\r\n');
    expect(linksIn(t.buffer), ['https://example.org/abcdefghij', 'https://example.org/abcdefghijand']);
  });

  test('one word below a link that nearly fills its row is likely just that', () {
    final t = screen(30, 10, 'https://example.org/abcdefgh\r\nDone\r\n');
    expect(linksIn(t.buffer).first, 'https://example.org/abcdefgh');
    final u = screen(30, 10, 'https://example.org/abcdefgh\r\ni?x=1\r\n');
    expect(linksIn(u.buffer).first, 'https://example.org/abcdefghi?x=1');
  });

  test('two links written as one word', () {
    final t = screen(90, 10, "[https://a.example/x](https://a.example/y) ['https://a.example/1','https://b.example/2']\r\n");
    expect(linksIn(t.buffer),
        ['https://a.example/1', 'https://b.example/2', 'https://a.example/x', 'https://a.example/y']);
  });

  test('one that ends well before the edge is not joined', () {
    final t = screen(40, 10, '\x1b[?1049hhttps://example.org/abc\r\nword\r\n');
    expect(linksIn(t.buffer), ['https://example.org/abc']);
  });

  test('the rows of a broken link all end in the same column', () {
    final t = screen(30, 10, '\x1b[?1049hhttps://example.org/abcdefghij\r\n${'k' * 28}\r\nword\r\n');
    expect(linksIn(t.buffer).first, 'https://example.org/abcdefghij${'k' * 28}');
  });

  test('two links below each other stay two', () {
    final t = screen(24, 10, '\x1b[?1049hhttps://example.org/abcd\r\nhttps://example.org/efgh\r\n');
    expect(linksIn(t.buffer), ['https://example.org/efgh', 'https://example.org/abcd']);
  });

  test('links behind text: only web pages, the newest first, once each, not without end', () {
    final links = HiddenLinks()
      ..add(['', 'https://a.example/1;2'.split(';').first, '2'])
      ..add(['id=1', 'javascript:alert(1)'])
      ..add(['', 'file:///etc/passwd'])
      ..add(['', 'ftp://a.example/1'])
      ..add(['', ''])
      ..add(['', 'https://b.example/'])
      ..add(['', 'https://a.example/1', '2']);
    expect(links.newestFirst, ['https://a.example/1;2', 'https://b.example/']);
    for (var i = 0; i < 50; i++) {
      links.add(['', 'https://c.example/$i']);
    }
    expect(links.newestFirst.length, 20);
    expect(links.newestFirst.first, 'https://c.example/49');
  });

  test('names of attached files need no quotes', () {
    expect(attachmentName('Screenshot 2026-12-24 at 10.30 (1).png'), 'Screenshot_2026-12-24_at_10.30_1_.png');
    expect(attachmentName(r"a'b$(rm -rf ~);c.txt"), 'a_b_rm_-rf_c.txt');
    expect(attachmentName('../../.ssh/authorized_keys'), 'ssh_authorized_keys');
    expect(attachmentName('-rf'), 'rf');
    expect(attachmentName('…'), 'file');
    expect(attachmentName('análise.pdf'), 'análise.pdf');
    expect(attachmentName('${'x' * 300}.jpeg'), '${'x' * 150}.jpeg');
    expect(attachmentName('${'図' * 100}.pdf'), '${'図' * 50}.pdf', reason: '3 bytes each');
    expect(numberedName('plot.png', 1), 'plot.png');
    expect(numberedName('plot.png', 3), 'plot-3.png');
    expect(numberedName('README', 2), 'README-2');
  });
}
