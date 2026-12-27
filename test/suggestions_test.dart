import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocket_ssh/widgets/touch_terminal.dart';
import 'package:xterm/xterm.dart';

/// Typing in the terminal with the keyboard's suggestions on: what goes to
/// the program, against a keyboard that composes, completes and replaces
/// words as Android's do.
void main() {
  late Terminal terminal;
  late StringBuffer out;
  final view = GlobalKey<TerminalViewState>();
  final focus = FocusNode();

  // As the app asks Gboard; the text the keyboard starts with is ". " there.
  Future<void> show(WidgetTester t, {bool suggestions = true, TextInputType type = TextInputType.url}) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TerminalView(
          terminal,
          key: view,
          focusNode: focus,
          deleteDetection: true,
          suggestions: suggestions,
          suggestionsType: type,
        ),
      ),
    ));
    await t.pump();
  }

  Future<void> open(WidgetTester t, {bool suggestions = true, TextInputType type = TextInputType.url}) async {
    terminal = Terminal();
    out = StringBuffer();
    terminal.onOutput = out.write;
    await t.pumpWidget(const SizedBox());
    t.testTextInput.log.clear();
    await show(t, suggestions: suggestions, type: type);
    view.currentState!.requestKeyboard();
    await t.pump();
  }

  /// The keyboard's text became [text], still composing it from [from] on.
  void keyboard(WidgetTester t, String text, {int? from, int? cursor}) => t.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: cursor ?? text.length),
          composing: from == null ? TextRange.empty : TextRange(start: from, end: text.length),
        ),
      );

  /// What the app last told the keyboard its text is.
  Map<dynamic, dynamic> told(WidgetTester t) =>
      t.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setEditingState').arguments as Map;

  Map<dynamic, dynamic> config(WidgetTester t) =>
      (t.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setClient').arguments as List)[1] as Map;

  /// [keys] typed into a program's empty line: \x7f takes a letter back.
  String line(String keys) {
    final letters = <String>[];
    for (final c in keys.characters) {
      if (c != '\x7f') {
        letters.add(c);
      } else {
        expect(letters, isNotEmpty, reason: 'a backspace too many in ${keys.codeUnits}');
        letters.removeLast();
      }
    }
    return letters.join();
  }

  testWidgets('the keyboard is told it may suggest, but not change, words', (t) async {
    await open(t);
    expect(config(t)['enableSuggestions'], isTrue);
    expect(config(t)['autocorrect'], isFalse);
    expect((config(t)['inputType'] as Map)['name'], 'TextInputType.url');
    // What the keyboard finds before the first word, or it suggests little.
    expect(told(t)['text'], '. ');
    expect(config(t)['enableIMEPersonalizedLearning'], isFalse);

    // Turned off while the keyboard is up, and on again.
    await show(t, suggestions: false);
    expect(config(t)['enableSuggestions'], isFalse);
    expect((config(t)['inputType'] as Map)['name'], 'TextInputType.emailAddress');
    expect(told(t)['text'], '  ');
    expect(t.testTextInput.isVisible, isTrue);
    await show(t);
    expect(config(t)['enableSuggestions'], isTrue);
    expect(t.testTextInput.isVisible, isTrue);
  });

  testWidgets('another keyboard gets another kind of field, and forgets the word begun', (t) async {
    await open(t);
    keyboard(t, '. hel');
    await show(t, type: TextInputType.text);
    expect((config(t)['inputType'] as Map)['name'], 'TextInputType.text');
    expect(config(t)['enableSuggestions'], isTrue);
    expect(told(t)['text'], '  ');
    expect(view.currentState!.typedText, '');
    keyboard(t, '  lo');
    expect(out.toString(), 'hello');

    // Changed while it is closed: what it starts with was not typed.
    view.currentState!.closeKeyboard();
    await t.pump();
    await show(t);
    expect(view.currentState!.typedText, '');
    view.currentState!.requestKeyboard();
    await t.pump();
    expect(told(t)['text'], '. ');
  });

  testWidgets('on an iPhone suggestions come with autocorrection, and dashes and quotes stay as typed', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await open(t);
      expect(config(t)['autocorrect'], isTrue);
      expect(config(t)['smartDashesType'], '0');
      expect(config(t)['smartQuotesType'], '0');
      await show(t, suggestions: false);
      expect(config(t)['autocorrect'], isFalse);
      expect(config(t)['smartDashesType'], '0');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('each letter goes at once, and a suggestion replaces the word', (t) async {
    await open(t);
    keyboard(t, '. h', from: 2);
    keyboard(t, '. he', from: 2);
    expect(out.toString(), 'he');
    keyboard(t, '. hel', from: 2);
    keyboard(t, '. hello ');
    expect(out.toString(), 'hello ');
    keyboard(t, '. hello wrold', from: 8);
    keyboard(t, '. hello world ');
    expect(out.toString(), 'hello wrold\x7f\x7f\x7f\x7forld ');
    expect(line(out.toString()), 'hello world ');
  });

  testWidgets('a swiped word and dictation that corrects itself', (t) async {
    await open(t);
    keyboard(t, '. please', from: 2);
    keyboard(t, '. please check', from: 8);
    keyboard(t, '. please check the raisins', from: 2);
    keyboard(t, '. please check the residuals');
    expect(line(out.toString()), 'please check the residuals');
  });

  testWidgets('accents and emoji are taken back whole', (t) async {
    await open(t);
    keyboard(t, '. e\u0301t', from: 2);
    keyboard(t, '. e', from: 2);
    expect(out.toString(), 'e\u0301t\x7f\x7fe');
    keyboard(t, '. ');
    out.clear();
    keyboard(t, '. 👩‍🔬');
    keyboard(t, '. ');
    expect(out.toString(), '👩‍🔬\x7f');
  });

  testWidgets('backspace, with and without text of its own', (t) async {
    await open(t);
    keyboard(t, '. ab', from: 2);
    keyboard(t, '. a', from: 2);
    keyboard(t, '. ');
    expect(out.toString(), 'ab\x7f\x7f');
    // Further back is what was on the line before.
    keyboard(t, '.');
    expect(out.toString(), 'ab\x7f\x7f\x7f');
    expect(told(t)['text'], '. ');
    t.testTextInput.log.clear();
    keyboard(t, '.');
    expect(told(t)['text'], '. ');
    keyboard(t, '. c', from: 2);
    expect(out.toString(), 'ab\x7f\x7f\x7f\x7fc');
    // All of it gone at once is not a backspace more than was typed.
    keyboard(t, '');
    expect(out.toString(), 'ab\x7f\x7f\x7f\x7fc\x7f');
    expect(told(t)['text'], '. ');
  });

  testWidgets('backspace as a key press keeps the keyboard\'s text right', (t) async {
    await open(t);
    keyboard(t, '. helo');
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(out.toString(), 'helo\x7f');
    expect(told(t)['text'], '. hel');
    keyboard(t, '. hello ');
    expect(line(out.toString()), 'hello ');
    // With nothing typed, the program gets it as any other key.
    view.currentState!.forgetTyped();
    out.clear();
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(out.toString(), '\x7f');
  });

  testWidgets('a key goes out in the middle of a word', (t) async {
    await open(t);
    keyboard(t, '. ls', from: 2);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(out.toString(), 'ls\x1b[D');
  });

  testWidgets('once forgotten, the word is not taken back any more', (t) async {
    await open(t);
    keyboard(t, '. ind', from: 2);
    view.currentState!.forgetTyped(); // Tab completed it, say
    expect(told(t)['text'], '. ');
    expect(told(t)['composingBase'], -1);
    out.clear();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    keyboard(t, '. ind', from: 2);
    expect(out.toString(), 'ind', reason: 'a new word, even if it is the same');
  });

  testWidgets('letters typed before the keyboard hears that its text is forgotten', (t) async {
    await open(t);
    keyboard(t, '. ind', from: 2);
    view.currentState!.forgetTyped();
    out.clear();
    keyboard(t, '. ind'); // it finished the word meanwhile
    expect(out.toString(), '');
    keyboard(t, '. ind x');
    keyboard(t, '. ind xy');
    expect(out.toString(), ' xy');
    keyboard(t, '. z'); // now it has heard
    expect(out.toString(), ' xyz');
  });

  testWidgets('the same again at once is typed again', (t) async {
    await open(t);
    keyboard(t, '. y', from: 2);
    view.currentState!.forgetTyped(); // Enter, say
    await t.pump();
    keyboard(t, '. y', from: 2);
    expect(out.toString(), 'yy');
    view.currentState!.forgetTyped();
    await t.pump();
    keyboard(t, '. l', from: 2);
    keyboard(t, '. ls', from: 2);
    view.currentState!.forgetTyped();
    await t.pump();
    keyboard(t, '. l', from: 2);
    keyboard(t, '. ls', from: 2);
    expect(out.toString(), 'yylsls');
    // What isn't typed onto it shows that the keyboard has heard, too.
    out.clear();
    view.currentState!.forgetTyped();
    await t.pump();
    keyboard(t, '. l', from: 2);
    keyboard(t, '. lsof ');
    expect(out.toString(), 'lsof ');
  });

  testWidgets('a busy app gets letters late, and still none twice', (t) async {
    await open(t);
    keyboard(t, '. please check', from: 9);
    // The system is told that the text is forgotten, and doesn't answer yet.
    final heard = Completer<ByteData?>();
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler(SystemChannels.textInput.name, (_) => heard.future);
    view.currentState!.forgetTyped();
    out.clear();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    keyboard(t, '. please check i', from: 15);
    keyboard(t, '. please check it', from: 15);
    expect(out.toString(), ' it');
    heard.complete(SystemChannels.textInput.codec.encodeSuccessEnvelope(null));
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    out.clear();
    keyboard(t, '. please check it');
    expect(out.toString(), 'please check it', reason: 'dictated again');

    // Forgotten again before the first answer: that one is no answer to it.
    view.currentState!.forgetTyped();
    await t.pump();
    final first = Completer<ByteData?>();
    final answers = [first.future, Completer<ByteData?>().future];
    messenger.setMockMessageHandler(SystemChannels.textInput.name, (_) => answers.removeAt(0));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    keyboard(t, '. one');
    view.currentState!.forgetTyped();
    keyboard(t, '. two');
    view.currentState!.forgetTyped();
    expect(answers, isEmpty);
    first.complete(SystemChannels.textInput.codec.encodeSuccessEnvelope(null));
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    out.clear();
    keyboard(t, '. twos');
    expect(out.toString(), 's');
    t.testTextInput.register();
  });

  testWidgets('whole words are told from keys typed', (t) async {
    await open(t);
    final words = <(String, bool)>[];
    terminal.onOutput = (s) => words.add((s, view.currentState!.typingWord));
    keyboard(t, '. h', from: 2);
    keyboard(t, '. ', from: 2);
    keyboard(t, '. hel', from: 2);
    keyboard(t, '. has ');
    expect(words, [('h', false), ('\x7f', false), ('hel', true), ('\x7f', true), ('\x7f', true), ('as ', true)]);
    expect(view.currentState!.typingWord, isFalse);
    expect(view.currentState!.typedText, 'has ');
    view.currentState!.forgetTyped();
    expect(view.currentState!.typedText, '');
  });

  testWidgets('forgotten while a letter is being sent', (t) async {
    await open(t);
    terminal.onOutput = (s) {
      out.write(s);
      view.currentState!.forgetTyped(evenTyping: s == 'c');
    };
    keyboard(t, '. ab');
    expect(told(t)['text'], '. ');
    expect(t.testTextInput.log.where((c) => c.method == 'TextInput.setEditingState'), hasLength(1),
        reason: 'its own letters are no reason to forget');
    keyboard(t, '. abc');
    expect(t.testTextInput.log.where((c) => c.method == 'TextInput.setEditingState'), hasLength(2));
    expect(out.toString(), 'abc');
  });

  testWidgets('the cursor can\'t be moved into what was typed', (t) async {
    await open(t);
    keyboard(t, '. hello');
    keyboard(t, '. hello', cursor: 4);
    expect(told(t)['text'], '. hello');
    expect(told(t)['selectionBase'], 7);
    expect(out.toString(), 'hello');
  });

  testWidgets('a keyboard opened again starts with an empty word', (t) async {
    await open(t);
    keyboard(t, '. hello');
    view.currentState!.closeKeyboard();
    await t.pump();
    t.testTextInput.log.clear();
    await t.sendKeyEvent(LogicalKeyboardKey.backspace); // of a real keyboard
    view.currentState!.forgetTyped();
    expect(t.testTextInput.log, isEmpty, reason: 'it could be another text field\'s keyboard now');
    view.currentState!.requestKeyboard();
    await t.pump();
    expect(told(t)['text'], '. ');
    out.clear();
    keyboard(t, '. hello');
    expect(out.toString(), 'hello', reason: 'typed anew');
    keyboard(t, '. hell');
    expect(out.toString(), 'hello\x7f');
  });

  testWidgets('a long text is forgotten between two words', (t) async {
    await open(t);
    final long = 'word ' * 90;
    keyboard(t, '. ${long.trimRight()}', from: 2);
    expect(told(t)['text'], '. ');
    keyboard(t, '. ${long.trimRight()}');
    expect(t.testTextInput.log.where((c) => c.method == 'TextInput.setEditingState'), hasLength(1), reason: 'not in a word');
    keyboard(t, '. $long');
    expect(told(t)['text'], '. ');
    expect(t.testTextInput.log.where((c) => c.method == 'TextInput.setEditingState'), hasLength(2));
    expect(out.toString(), long);
  });

  testWidgets('without suggestions, typing goes as before', (t) async {
    await open(t, suggestions: false);
    keyboard(t, '  a');
    expect(out.toString(), 'a');
    expect(told(t)['text'], '  ');
    keyboard(t, ' ');
    expect(out.toString(), 'a\x7f');
  });

  testWidgets('whatever the keyboard does, the program has the same text', (t) async {
    const words = ['ls', 'hello', 'hell', 'help', 'été', 'naïve', '日本', '👍', 'the', 'then', 'a', '--all', 'x.'];
    for (var seed = 0; seed < 60; seed++) {
      final r = Random(seed);
      String word() => words[r.nextInt(words.length)];
      await open(t);
      var typed = '';
      var done = ''; // forgotten, but still on the line
      for (var i = 0; i < 80; i++) {
        switch (r.nextInt(7)) {
          case 0 || 1:
            typed += word();
          case 2:
            typed += '${word()} ';
          case 3:
            typed = typed.characters.skipLast(1).string;
          case 4: // a suggestion for the last word
            typed = '${typed.substring(0, typed.lastIndexOf(' ') + 1)}${word()} ';
          case 5: // a correction further back
            if (typed.isNotEmpty) typed = typed.replaceFirst('h', 'H', r.nextInt(typed.length));
          case 6:
            if (r.nextInt(4) > 0) continue;
            view.currentState!.forgetTyped();
            done += typed;
            typed = '';
            await t.pump(); // the system has heard of it: the 0.2 s begin now
            await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 201)));
            continue;
        }
        keyboard(t, '. $typed', from: r.nextBool() ? 2 + typed.lastIndexOf(' ') + 1 : null);
        expect(line(out.toString()), '$done$typed', reason: 'seed $seed, step $i');
        if (told(t)['text'] == '. ' && typed.length > 400) {
          done += typed;
          typed = '';
        }
      }
    }
  });

  test('password prompts', () {
    for (final s in [
      "[sudo] password for me: ",
      'Password:',
      "me@host's password: ",
      "Enter passphrase for key '/home/me/.ssh/id': ",
      '│ Password: ',
      'Wachtwoord: ',
      'Enter PIN: ',
      '[sudo] password for me: ****',
      'Password: •••',
      "Password for 'https://me@example.com': ",
      'Verification code: ',
      'Password for me@host? ',
      'Enter your password? ',
      '密码：',
      'Пароль: ',
      'Security code: ',
      '2FA code: ',
    ]) {
      expect(isPasswordPrompt(s), isTrue, reason: s);
    }
    for (final s in [r'$ ', r'$ passwd', 'Password: x', '> change the password', '> did you change the password? ', 'Password: **x', 'shipping: ', '']) {
      expect(isPasswordPrompt(s), isFalse, reason: s);
    }
  });

  group('a prompt that takes more than one row', () {
    const prompt = "Enter passphrase for key '/home/me/.ssh/id_ed25519': ";
    Terminal at(int columns) => Terminal()..resize(columns, 12);

    /// As zellij does: a pane from [left] on, [width] wide within borders,
    /// each row put in its place.
    void pane(Terminal t, String text, int left, int width) {
      final rows = [for (var i = 0; i < text.length; i += width) text.substring(i, min(i + width, text.length))];
      for (var i = 0; i < rows.length; i++) {
        t.write('\x1b[${i + 2};${left}H│${rows[i].padRight(width)}│');
      }
      t.write('\x1b[${rows.length + 1};${left + 1 + rows.last.length}H');
    }

    test('wrapped by the terminal', () {
      for (var columns = 12; columns < 70; columns++) {
        for (final p in [prompt, prompt.trimRight()]) {
          final t = at(columns)..write('\$ ssh-add\r\n$p');
          expect(textBeforeCursor(t.buffer).trimRight(), endsWith(prompt.trimRight()), reason: '$columns columns');
          expect(isPasswordPrompt(textBeforeCursor(t.buffer)), isTrue);
        }
      }
    });

    test('in a pane of zellij', () {
      final t = at(60);
      pane(t, 'a password is asked for here: '.padRight(100, 'x'), 1, 20);
      pane(t, prompt, 23, 25);
      expect(textBeforeCursor(t.buffer), endsWith(prompt));
      pane(t, '\$ '.padRight(75), 23, 25);
      t.write('\x1b[2;26H');
      expect(textBeforeCursor(t.buffer), '\$ ');
    });

    test('what is above it is no part of it', () {
      final t = at(60)..write('The password is asked for next.\r\nName: ');
      expect(textBeforeCursor(t.buffer), 'Name: ');
      expect(isPasswordPrompt(textBeforeCursor(t.buffer)), isFalse);
    });

    test('at the edges', () {
      expect(textBeforeCursor(at(1).buffer), '');
      expect(textBeforeCursor(at(60).buffer), '');
      final t = at(20)..write('x' * 20);
      expect(textBeforeCursor(t.buffer), 'x' * 20);
    });
  });

  test('a question of the user\'s own', () {
    expect(isOwnQuestion('> about the token: ', 'about the token: '), isTrue);
    expect(isOwnQuestion('> and now about the to ken: ', 'and now about the token: i'), isTrue);
    expect(isOwnQuestion('[sudo] password for me: ', 'pa:ss'), isFalse);
    // Slow to show, with another colon typed since.
    expect(isOwnQuestion('> the token: ', 'the token: https://x'), isTrue);
    // Typed ahead of the prompt: its colon is not that of the prompt.
    expect(isOwnQuestion('[sudo] password for me: ', ':secret'), isFalse);
    expect(isOwnQuestion('the token: x Password: ', 'the token: x'), isFalse);
    expect(isOwnQuestion('Password: ', ''), isFalse);
    expect(isOwnQuestion('Password: ', 'y'), isFalse);
  });

  test('the wheel is told from a click', () {
    for (final mode in MouseReportMode.values) {
      for (final (code, wheel) in [(0, false), (2, false), (64, true), (65, true), (80, true)]) {
        final report = mouseReport(code, const CellOffset(3, 4), mode);
        if (report != null && isMouseReport(report)) expect(isWheelReport(report), wheel, reason: '$mode $code');
      }
    }
    expect(isWheelReport('a'), isFalse);
    expect(isWheelReport('\x1b[M'), isFalse);
    expect(isWheelReport('\x1b[<'), isFalse);
  });
}
