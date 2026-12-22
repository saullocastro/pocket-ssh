import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/painting.dart' show TextScaler;
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/src/ui/painter.dart'; // ignore: implementation_imports
import 'package:xterm/src/ui/powerline.dart'; // ignore: implementation_imports
import 'package:xterm/xterm.dart';

/// [text] as the terminal paints it on its first line.
class Painted {
  Painted._(this.cell, this.scale, this.width, this.bytes);

  final double scale; // pixels to a point
  final Size cell;
  final int width;
  final ByteData bytes;

  static Future<Painted> of(String text, {double fontSize = 13, double scale = 4}) async {
    final terminal = Terminal()..write(text);
    final painter = TerminalPainter(
      theme: TerminalThemes.defaultTheme,
      textStyle: TerminalStyle(fontSize: fontSize),
      textScaler: TextScaler.noScaling,
    );
    final cell = painter.cellSize;
    final recorder = PictureRecorder();
    painter.paintLine(Canvas(recorder)..scale(scale), Offset.zero, terminal.buffer.lines[0]);
    final width = (cell.width * 4 * scale).ceil();
    final image = recorder.endRecording().toImageSync(width, (cell.height * scale).ceil());
    return Painted._(cell, scale, width, (await image.toByteData())!);
  }

  /// The colour at [x], [y] (0 to 1, across and down) of cell [column].
  Color at(double x, double y, {int column = 1}) {
    final px = ((column + x) * cell.width * scale).floor();
    final py = (y * cell.height * scale).floor();
    final rgba = bytes.getUint32((py * width + px) * 4);
    return Color(((rgba & 0xFF) << 24) | (rgba >> 8));
  }
}

void main() {
  const red = Color(0xFFFF0000), blue = Color(0xFF0000FF);

  /// The character in red on blue, in column 1.
  Future<Painted> glyph(int code, {String style = ''}) =>
      Painted.of(' \x1b[38;2;255;0;0;48;2;0;0;255${style}m${String.fromCharCode(code)}');

  // Near the corners, the middle of each side, and the middle: whether the
  // solid shape covers them.
  const spots = {
    'top left': (.15, .04), 'top right': (.85, .04), 'left': (.06, .5), 'middle': (.5, .5),
    'right': (.94, .5), 'bottom left': (.15, .96), 'bottom right': (.85, .96),
  };
  const solid = {
    0xE0B0: {'left', 'middle', 'right'},
    0xE0B2: {'left', 'middle', 'right'},
    0xE0B4: {'left', 'middle', 'right', 'top left', 'bottom left'},
    0xE0B6: {'left', 'middle', 'right', 'top right', 'bottom right'},
    0xE0B8: {'left', 'bottom left', 'bottom right'},
    0xE0BA: {'right', 'bottom left', 'bottom right'},
    0xE0BC: {'left', 'top left', 'top right'},
    0xE0BE: {'right', 'top left', 'top right'},
  };

  for (final MapEntry(key: code, value: covered) in solid.entries) {
    final name = 'U+${code.toRadixString(16).toUpperCase()}';
    testWidgets('$name is drawn as its shape', (tester) async {
      await tester.runAsync(() async {
        final p = await glyph(code);
        for (final MapEntry(key: spot, value: (x, y)) in spots.entries) {
          // The slants' edge runs through the middle.
          if (spot == 'middle' && code >= 0xE0B8) continue;
          expect(p.at(x, y), covered.contains(spot) ? red : blue, reason: spot);
        }
      });
    });
  }

  testWidgets('arrows point the right way', (tester) async {
    await tester.runAsync(() async {
      final right = await glyph(0xE0B0), left = await glyph(0xE0B2);
      expect([right.at(.2, .25), right.at(.8, .25)], [red, blue]);
      expect([left.at(.2, .25), left.at(.8, .25)], [blue, red]);
    });
  });

  // Where each line passes, and the matching spot on the other side.
  const thin = {
    0xE0B1: ((.95, .5), (.05, .5)),
    0xE0B3: ((.05, .5), (.95, .5)),
    0xE0B5: ((.95, .5), (.05, .5)),
    0xE0B7: ((.05, .5), (.95, .5)),
    0xE0B9: ((.25, .25), (.75, .25)),
    0xE0BB: ((.75, .25), (.25, .25)),
    0xE0BD: ((.75, .25), (.25, .25)),
    0xE0BF: ((.25, .25), (.75, .25)),
  };
  for (final MapEntry(key: code, value: (on, off)) in thin.entries) {
    testWidgets('U+${code.toRadixString(16).toUpperCase()} is drawn as a line', (tester) async {
      await tester.runAsync(() async {
        final p = await glyph(code);
        expect(p.at(on.$1, on.$2), red);
        expect(p.at(off.$1, off.$2), blue);
      });
    });
  }

  // Beside the tip, outside the triangle; and as far on the other side,
  // inside it.
  const triangles = {
    0x23F4: ((.2, .35), (.8, .35)),
    0x23F5: ((.8, .35), (.2, .35)),
    0x23F6: ((.15, .25), (.15, .75)),
    0x23F7: ((.15, .75), (.15, .25)),
  };
  for (final MapEntry(key: code, value: (outside, inside)) in triangles.entries) {
    testWidgets('U+${code.toRadixString(16).toUpperCase()} is drawn as a triangle pointing its way', (tester) async {
      await tester.runAsync(() async {
        final p = await glyph(code);
        expect(p.at(.5, .5), red);
        expect(p.at(inside.$1, inside.$2), red);
        expect(p.at(outside.$1, outside.$2), blue);
        expect([p.at(.5, .04), p.at(.5, .96)], [blue, blue], reason: 'the size of a letter, not the whole cell');
      });
    });
  }

  test('the characters beside those drawn are left to the font', () {
    expect([0xE0AF, 0xE0B0, 0xE0BF, 0xE0C0].map(Powerline.draws), [false, true, true, false]);
    expect([0x23F3, 0x23F4, 0x23F7, 0x23F8].map(MediumTriangle.draws), [false, true, true, false]);
  });

  testWidgets('a faint arrow is drawn faint', (tester) async {
    await tester.runAsync(() async {
      final c = (await glyph(0xE0B0, style: ';2')).at(.2, .5);
      expect(c.r, closeTo(.5, .02));
      expect(c.b, closeTo(.5, .02));
    });
  });

  testWidgets('no line shows where an arrow joins the segment it continues', (tester) async {
    await tester.runAsync(() async {
      // A red segment ending in an arrow over a blue one, and the reverse.
      // Like on most phones, the cells don't start on whole pixels.
      Future<Painted> phone(String text) => Painted.of(text, fontSize: 12.7, scale: 2.625);
      final right = await phone('\x1b[48;2;255;0;0m \x1b[38;2;255;0;0;48;2;0;0;255m\uE0B0');
      final left = await phone('\x1b[48;2;0;0;255m \x1b[38;2;255;0;0m\uE0B2\x1b[48;2;255;0;0m ');
      for (var x = -.2; x < .2; x += .02) {
        expect(right.at(x, .5), red, reason: 'the arrow to the right, at $x');
        expect(left.at(1 + x, .5), red, reason: 'the arrow to the left, at $x');
      }
    });
  });

  testWidgets('reverse video swaps the colours of an arrow', (tester) async {
    await tester.runAsync(() async {
      final p = await glyph(0xE0B0, style: ';7');
      expect(p.at(.2, .5), blue);
      expect(p.at(.85, .04), red);
    });
  });
}
