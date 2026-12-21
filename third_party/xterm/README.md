# xterm.dart, with two fixes

This is [xterm.dart](https://github.com/TerminalStudio/xterm.dart) 4.0.0 at upstream commit `d35ba2cc72d0b89b0fd19af69d57df2c02f26a16` (MIT licence, see [LICENSE](LICENSE)): its `lib/` folder, unchanged except for the two fixes below, each marked with a `Pocket SSH:` comment. Pocket SSH uses it through a path dependency in `pubspec.yaml`.

## The fixes

`lib/src/ui/scroll_handler.dart`: the scroll view that turns swipes into mouse-wheel events is made anew, at offset 0, each time a program switches to the alternate screen, but `lastLineOffset` kept the offset reached in the previous one. The first swipe after leaving and re-entering zellij, vim or htop then sent that many wheel events the wrong way before the right ones. It is now reset when the screen switches, and the scroll view is keyed by the number of switches, so it always starts anew with it, even when a program leaves and comes back between two frames (both arriving in one burst from the network). Until the next frame, the view from before the switch can still report scrolling (a drag or a fling in progress); that is ignored. The offset is also kept in pixels and turned into lines with the current line height each time: upstream kept a line count, so after a font size change (a pinch) the next swipe sent a burst of wheel events, often the wrong way.

`lib/src/ui/infinite_scroll_view.dart`: when the scroll view's `Scrollable` replaces its scroll position, `_RenderInfiniteScrollView.position` moved a `markNeedsLayout` listener (which was never added) instead of its `_onScroll` listener. It kept listening to the old position, so in a full-screen program with the mouse on (zellij, tmux, vim), swipes stopped turning into mouse-wheel events, for good. A `Scrollable` replaces its position whenever something it depends on changes: the scroll behaviour, the theme (the phone switching between light and dark mode), the screen's pixel ratio or gesture settings.

To see every change against upstream, compare this folder with that commit's `lib/`: `git diff --no-index <upstream>/lib third_party/xterm/lib`.
