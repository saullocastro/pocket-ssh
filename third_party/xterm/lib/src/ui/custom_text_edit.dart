import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class CustomTextEdit extends StatefulWidget {
  CustomTextEdit({
    super.key,
    required this.child,
    required this.onInsert,
    required this.onDelete,
    required this.onComposing,
    required this.onAction,
    required this.onKeyEvent,
    required this.focusNode,
    this.autofocus = false,
    this.readOnly = false,
    // this.initEditingState = TextEditingValue.empty,
    this.inputType = TextInputType.text,
    this.inputAction = TextInputAction.newline,
    this.keyboardAppearance = Brightness.light,
    this.deleteDetection = false,
    this.suggestions = false,
  });

  final Widget child;

  final void Function(String) onInsert;

  final void Function() onDelete;

  final void Function(String?) onComposing;

  final void Function(TextInputAction) onAction;

  final KeyEventResult Function(FocusNode, KeyEvent) onKeyEvent;

  final FocusNode focusNode;

  final bool autofocus;

  final bool readOnly;

  final TextInputType inputType;

  final TextInputAction inputAction;

  final Brightness keyboardAppearance;

  final bool deleteDetection;

  /// Pocket SSH: whether the keyboard may suggest and complete words, and
  /// take swipes. Needs [deleteDetection]. See [CustomTextEditState._mirror].
  final bool suggestions;

  @override
  CustomTextEditState createState() => CustomTextEditState();
}

class CustomTextEditState extends State<CustomTextEdit> with TextInputClient {
  TextInputConnection? _connection;

  @override
  void initState() {
    widget.focusNode.addListener(_onFocusChange);
    super.initState();
  }

  @override
  void didUpdateWidget(CustomTextEdit oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.focusNode != oldWidget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
    }

    if (!_shouldCreateInputConnection) {
      _closeInputConnectionIfNeeded();
    } else {
      if (oldWidget.readOnly && widget.focusNode.hasFocus) {
        _openInputConnection();
      } else if (oldWidget.suggestions != widget.suggestions || oldWidget.inputType != widget.inputType) {
        // Pocket SSH: the keyboard learns what it may do when it is attached.
        if (hasInputConnection) {
          _closeInputConnectionIfNeeded();
          _openInputConnection();
        } else {
          _currentEditingState = _initEditingState;
        }
      }
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChange);
    _closeInputConnectionIfNeeded();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onKeyEvent: _onKeyEvent,
      child: widget.child,
    );
  }

  bool get hasInputConnection => _connection != null && _connection!.attached;

  void requestKeyboard() {
    if (widget.focusNode.hasFocus) {
      _openInputConnection();
    } else {
      widget.focusNode.requestFocus();
    }
  }

  void closeKeyboard() {
    if (hasInputConnection) {
      _connection?.close();
    }
  }

  void setEditingState(TextEditingValue value) {
    _currentEditingState = value;
    // Pocket SSH: not once it is closed, or it could reach another text field.
    if (hasInputConnection) _connection!.setEditingState(value);
  }

  void setEditableRect(Rect rect, Rect caretRect) {
    if (!hasInputConnection) {
      return;
    }

    _connection?.setEditableSizeAndTransform(
      rect.size,
      Matrix4.translationValues(0, 0, 0),
    );

    _connection?.setCaretRect(caretRect);
  }

  void _onFocusChange() {
    _openOrCloseInputConnectionIfNeeded();
  }

  KeyEventResult _onKeyEvent(FocusNode focusNode, KeyEvent event) {
    // Pocket SSH: with suggestions, the word being written was sent already,
    // so no key has to wait for it.
    if (widget.suggestions) {
      return _backspaceKey(event) ? KeyEventResult.handled : widget.onKeyEvent(focusNode, event);
    }

    if (_currentEditingState.composing.isCollapsed) {
      return widget.onKeyEvent(focusNode, event);
    }

    return KeyEventResult.skipRemainingHandlers;
  }

  void _openOrCloseInputConnectionIfNeeded() {
    if (widget.focusNode.hasFocus && widget.focusNode.consumeKeyboardToken()) {
      _openInputConnection();
    } else if (!widget.focusNode.hasFocus) {
      _closeInputConnectionIfNeeded();
    }
  }

  bool get _shouldCreateInputConnection => kIsWeb || !widget.readOnly;

  void _openInputConnection() {
    if (!_shouldCreateInputConnection) {
      return;
    }

    if (hasInputConnection) {
      _connection!.show();
    } else {
      final config = TextInputConfiguration(
        inputType: widget.inputType,
        inputAction: widget.inputAction,
        keyboardAppearance: widget.keyboardAppearance,
        // Pocket SSH: on Android a word is only suggested, never changed by
        // itself; iPhones have no suggestions without autocorrection.
        autocorrect: widget.suggestions && defaultTargetPlatform == TargetPlatform.iOS,
        enableSuggestions: widget.suggestions,
        enableIMEPersonalizedLearning: false,
        // Pocket SSH: or an iPhone turns -- into a dash and " into a curly
        // quote, which no shell understands.
        smartDashesType: SmartDashesType.disabled,
        smartQuotesType: SmartQuotesType.disabled,
      );

      _connection = TextInput.attach(this, config);

      _connection!.show();

      // setEditableRect(Rect.zero, Rect.zero);

      _currentEditingState = _initEditingState;
      _forgotten = null;
      _connection!.setEditingState(_initEditingState);
    }
  }

  void _closeInputConnectionIfNeeded() {
    if (_connection != null && _connection!.attached) {
      _connection!.close();
      _connection = null;
    }
  }

  TextEditingValue get _initEditingState => widget.deleteDetection
      ? TextEditingValue(
          // Pocket SSH: after blanks alone, Gboard at first takes them for a
          // part of the word and suggests little; after the end of a sentence
          // it doesn't. It is the one asked for this type.
          text: widget.suggestions && widget.inputType == TextInputType.url ? '. ' : '  ',
          selection: const TextSelection.collapsed(offset: 2),
        )
      : const TextEditingValue(
          text: '',
          selection: TextSelection.collapsed(offset: 0),
        );

  late var _currentEditingState = _initEditingState.copyWith();

  @override
  TextEditingValue? get currentTextEditingValue {
    return _currentEditingState;
  }

  @override
  AutofillScope? get currentAutofillScope {
    return null;
  }

  // Pocket SSH: typing with suggestions.
  //
  // Upstream sends a word once the keyboard is done composing it, and then
  // empties the keyboard's text. With suggestions on, that would hold back
  // every word until the space after it: a Tab, Ctrl+C or arrow from the
  // app's own keys would overtake it, and programs that react to each letter
  // (completion, search) would see nothing. So every change of the
  // keyboard's text is sent at once, as backspaces for what went and then
  // what is new, and the text stays, for the keyboard to complete, replace
  // or swipe on from. It is forgotten when anything else changes the line
  // being written ([forgetTyped]).

  /// Sending what the keyboard typed.
  bool _typing = false;

  /// [forgetTyped] was asked for while [_typing].
  bool _forgetAfter = false;

  /// The keyboard's text when it was last forgotten. Letters typed before
  /// the keyboard hears of it still come after it.
  String? _forgotten;
  int _forgets = 0;

  /// Runs from when the system had heard that it is forgotten: the keyboard,
  /// an app of its own, hears it a moment later.
  final _sinceHeard = Stopwatch();

  /// What the keyboard typed since its text was last forgotten; empty
  /// without suggestions.
  String get typedText => _Change._typed(_initEditingState.text, _currentEditingState.text);

  /// What is being sent is more than one key typed: a whole word, or one in
  /// place of another.
  bool get typingWord => _typingWord;
  bool _typingWord = false;

  /// More than the keyboard needs to know to suggest the next word.
  static const _maxTyped = 400;

  /// The line being written changed by other means than this keyboard's
  /// text (another key, a paste, a new connection): its text no longer
  /// stands for what is before the cursor. Does nothing while that text is
  /// being sent, unless [evenTyping]: what it typed became something else
  /// (with Ctrl, say).
  void forgetTyped({bool evenTyping = false}) {
    if (_typing) {
      if (evenTyping) _forgetAfter = true;
      return;
    }
    if (!widget.suggestions || _currentEditingState.text == _initEditingState.text) return;
    _forgotten = _currentEditingState.text;
    final n = ++_forgets;
    _sinceHeard
      ..stop()
      ..reset();
    _currentEditingState = _initEditingState;
    if (!hasInputConnection) return;
    // As the connection's setEditingState, but that doesn't tell when it is
    // done, and with a busy app that can take any time.
    SystemChannels.textInput
        .invokeMethod<void>('TextInput.setEditingState', _initEditingState.toJSON())
        .then((_) {
      if (n == _forgets) _sinceHeard.start();
    }, onError: (_) {});
  }

  void _mirror(TextEditingValue value) {
    final init = _initEditingState.text;
    final text = value.text;
    var change = _Change(init, _currentEditingState.text, text);
    final forgotten = _forgotten;
    var late = false;
    if (forgotten != null) {
      if (_sinceHeard.elapsedMilliseconds > 200) {
        _forgotten = null;
      } else {
        // Typed onto the forgotten text? Just the same text again, once the
        // system has heard, is new: "y", Enter and "y", say.
        final onto = _Change(init, forgotten, text), heard = _sinceHeard.isRunning;
        if (onto.size < change.size && !(heard && onto.size == 0)) {
          change = onto;
          late = true;
        } else if (heard) {
          _forgotten = null;
        }
      }
    }

    // The keyboard has text of its own again only once it has heard that
    // the old one is forgotten.
    _currentEditingState = late ? _initEditingState : value;
    if (late) _forgotten = text;

    _typing = true;
    _typingWord = change.size > 1;
    _forgetAfter = false;
    try {
      for (var i = 0; i < change.deleted; i++) {
        widget.onDelete();
      }
      if (change.inserted.isNotEmpty) widget.onInsert(change.inserted);
    } finally {
      _typing = _typingWord = false;
    }
    if (late) return;

    final composing = !value.composing.isCollapsed;
    if (!text.startsWith(init)) {
      setEditingState(_initEditingState);
    } else if (_forgetAfter || (text.length > _maxTyped && !composing && text.endsWith(' '))) {
      forgetTyped();
    } else if (!composing && value.selection.isValid && value.selection.extentOffset != text.length) {
      // The terminal's cursor is always after the last letter typed.
      setEditingState(TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)));
    }
  }

  /// Backspace as a key press, as some keyboards send it: the keyboard's
  /// text has to follow.
  bool _backspaceKey(KeyEvent event) {
    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.backspace) return false;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isShiftPressed || keys.isMetaPressed) return false;
    final init = _initEditingState.text;
    final text = _currentEditingState.text;
    if (text.length <= init.length) return false;
    final rest = init + text.substring(init.length).characters.skipLast(1).string;
    _mirror(TextEditingValue(text: rest, selection: TextSelection.collapsed(offset: rest.length)));
    setEditingState(_currentEditingState);
    return true;
  }

  @override
  void updateEditingValue(TextEditingValue value) {
    if (widget.suggestions) return _mirror(value);

    _currentEditingState = value;

    // Get input after composing is done
    if (!_currentEditingState.composing.isCollapsed) {
      final text = _currentEditingState.text;
      final composingText = _currentEditingState.composing.textInside(text);
      widget.onComposing(composingText);
      return;
    }

    widget.onComposing(null);

    if (_currentEditingState.text.length < _initEditingState.text.length) {
      widget.onDelete();
    } else {
      final textDelta = _currentEditingState.text.substring(
        _initEditingState.text.length,
      );

      widget.onInsert(textDelta);
    }

    // Reset editing state if composing is done
    if (_currentEditingState.composing.isCollapsed &&
        _currentEditingState.text != _initEditingState.text) {
      _connection!.setEditingState(_initEditingState);
    }
  }

  @override
  void performAction(TextInputAction action) {
    // print('performAction $action');
    widget.onAction(action);
  }

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {
    // print('updateFloatingCursor $point');
  }

  @override
  void showAutocorrectionPromptRect(int start, int end) {
    // print('showAutocorrectionPromptRect');
  }

  @override
  void connectionClosed() {
    // print('connectionClosed');
  }

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {
    // print('performPrivateCommand $action');
  }

  @override
  void insertTextPlaceholder(Size size) {
    // print('insertTextPlaceholder');
  }

  @override
  void removeTextPlaceholder() {
    // print('removeTextPlaceholder');
  }

  @override
  void showToolbar() {
    // print('showToolbar');
  }
}

/// Pocket SSH: what turns the text [old] into [text], typed at its end:
/// backspaces, then letters. Both start with [init], which was never typed;
/// a backspace into it, with nothing typed left, is one more backspace.
class _Change {
  _Change(String init, String old, String text) {
    final before = _typed(init, old).characters.toList();
    final after = _typed(init, text).characters.toList();
    var same = 0;
    while (same < before.length && same < after.length && before[same] == after[same]) {
      same++;
    }
    inserted = after.skip(same).join();
    final earlier = before.isEmpty && after.isEmpty && text.length < init.length;
    deleted = earlier ? 1 : before.length - same;
  }

  late final int deleted;
  late final String inserted;

  int get size => deleted + inserted.length;

  static String _typed(String init, String text) {
    var n = 0;
    while (n < init.length && n < text.length && init[n] == text[n]) {
      n++;
    }
    return text.substring(n);
  }
}
