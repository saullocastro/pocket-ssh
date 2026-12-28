# Changelog

Newest first. Each `## X.Y.Z (date)` section becomes the notes of the GitHub Release for `vX.Y.Z`.

## 1.7.7 (2026-12-28)

- **After a login that failed, the app no longer logs in by itself when it starts.** The system closes the app now and then, and at the next start it opens your sessions again. If the server had refused the login, that was one more failed login at each start, and servers may ban who has too many. Now the session says so, and waits until you press Enter or tap ⟳. The same goes when the app was closed while the server, after refusing a password or after your key, was asking for a password or code. After you change how the host logs in, the next start connects again.
- **A server that turns you away by hanging up is recognised.** That looks like a network that broke, so the app went on trying: six times, and again each time you came back to it. Now it stops after three logins in a row that were cut off, says so, and tries once more only when you come back after an hour. Logins that merely get no answer, as on a weak mobile network, are tried again as before.
- What answers at a wrong port and only repeats what it was sent is no longer taken for an SSH server.
- The password box no longer says that the key was not enough, which it can't know, but that the key alone does not log you in.

## 1.7.6 (2026-12-28)

- **The passphrase of a key is asked for only once an SSH server has greeted.** Since 1.7.4 the app first checked that the connection was taken. But a machine that hangs still takes it, and some VPNs take it in the place of a machine that is off, so the passphrase could be asked for in vain. Now the app says so instead: that the server took the connection and said nothing, that it closed it, or what it said in place of a greeting, such as that it is too busy.
- **The password box says that the server has answered** and asks for the password, and that the key alone was not enough if the host has one.
- When a server that has you change your password at the login refuses the new one, the app no longer speaks of "the password or the code".

## 1.7.5 (2026-12-27)

- **Releases are built with the library versions of `pubspec.lock`.** The setup script replaced them with the newest ones allowed, so a build could have others than the source names. Now the script keeps them, and GitHub's builds stop if they changed. The versions named are brought up to date.
- **A login that the server refuses says what was refused**, instead of "Authentication failed. Check the username, password or key.": whether it was the key, the password or a code, as far as the server lets it know; that the server did answer; and that the server itself may have the problem if the login worked before. Cancelling the password is no longer called a failed login.
- **A password you typed is sent once.** When the server refused it, the app sent it a second time by itself before asking again, so one typing error counted as two failed logins; and on a server that asks for a one-time password next, the password was tried as that. Now you are asked again at once, with a word on why.
- **Reconnecting uses the password you typed last**, no longer an old saved one that the server had refused.
- **No password is asked for in vain:** the app first asks the server which ways of logging in it takes, as `ssh` does.
- What the app writes into the terminal about the connection, such as "Reconnecting in 5 s…", breaks between words on a narrow screen or with large letters. Only the first "Connecting to…" of a session may still break within one.

## 1.7.4 (2026-12-27)

- **Google's keyboard no longer corrects words in the terminal by itself** (Android). With *Word suggestions* on, it could correct a word when you pressed space, such as `pyton` to `python`, although the app asked it not to. It still suggests words and takes swipes, also right after it opens. It now has a `/` where the comma was; the comma is under `?123`. Pressing space twice after a word still makes a full stop, unless you turn that off in the keyboard's settings. Other keyboards work as before.
- **The passphrase of a key is asked for only once the server can be reached.** Before, the app asked first and connected afterwards, so you typed it even for a server that was off, or that needs a VPN you had not turned on.
- **Clearer messages when a connection fails.** Instead of the system's words, the app says what is known and what may help: that a server doesn't answer (it may be off, or need a VPN), that its address isn't found, that it refuses the connection, that the phone has no way to it, or that it takes the connection but says nothing. They break between words. File transfer and attaching no longer show internal error names.
- About names the authors with what each of them did.

## 1.7.3 (2026-12-24)

- **One way of copying.** *Copy* in the ⋮ menu (it was called *Copy selection*) does the same as *Copy* beside the selected text. *Copy with line breaks as shown* is gone.
- Copied text: a long `//` or `--` comment that was broken to fit the screen is more often joined again, while code below a comment stays apart in more cases, and so does a command that starts with `./`.

## 1.7.2 (2026-12-24)

- **Copied text has the line breaks of the text, not of the screen.** Claude Code breaks its answers into rows that fit the screen, and copying kept those breaks. A row that seems to have ended only because the next word had no room is now joined with the next one, also within a list, a command or a long link, and the margin before the rows is left out. Paragraphs, the points of a list, code, tables, lists of files and commands one below the other are meant to stay apart. The screen doesn't say why a row ended, so the app goes by how the rows end and begin, and is now and then wrong: look over a command before you run it. *Copy with line breaks as shown* in the ⋮ menu copies the rows just as they are.
- **Changing the terminal's width no longer mixes up a full scrollback.** Outside zellij and tmux, once a session had more than 10,000 rows, turning the phone or changing the width could put the rows in another order, or make the next change fail.
- **After `clear` in a shell outside zellij and tmux, selecting text copies that text.** It could mark and copy other rows, or nothing.
- **Text can be selected in tmux, less and vim also after they scrolled.** Outside zellij, the rows that had moved could not be selected.
- Making the terminal one column wider no longer fails with some Chinese, Japanese or Korean text, and copying such text leaves no blank where a narrower terminal had broken it.

## 1.7.1 (2026-12-24)

- **Copying from a session works as you would expect.**
  - Select text with a long press (drag on for more) or a double tap, and a bar with **Copy** comes up beside it. What you selected is copied, even if the program has drawn something else there since.
  - What you select in zellij or tmux itself now reaches the phone's clipboard (and in vim, if it is set up to copy through the terminal). They hand it to the terminal to copy, which the app ignored, though zellij said it was copied. The app shows what was copied, and does this only for the session on screen. A program can't read the clipboard.
  - Gaps that a program jumps over instead of writing blanks are copied as blanks: "hello world" could come out as "helloworld". The blanks at the ends of rows, and the frame of a zellij pane that fills the screen, are left out.
  - A selection can start or end on an empty spot, such as past the end of a short row.
- The note that a message may have arrived no longer covers that message after a restart, and waits until the Files screen is closed.

## 1.7.0 (2026-12-24)

- **Attach a photo or a file to a message.** The paperclip in the compose bar uploads what you pick to the folder `pocket-ssh-files` in your home folder on the server (made for you alone, if it isn't there) and puts the path in the message, for the agent to read. If the connection drops on the way, the file waits and is sent again once it is back. *Send* waits for the file, and ✕ gives it up. Nothing on the server is replaced: a second `plot.png` becomes `plot-2.png`. An iPhone's photos go as JPEG.
- **A message you are writing survives.** Phones close apps in the background to have room for others. What is in the compose bar is now kept for each saved host and is there again when you come back. So is a message the server hadn't confirmed yet, with a note that it may have arrived. (The note about a message put back after a drop now also waits for you to see it, if the session or the app was in the background.)
- **So do the open sessions.** When the phone closed the app, opening it again opens the same sessions and shows the one you were in: with a startup command, back in the same zellij session. Sessions you closed or disconnected yourself stay so.
- **Links in the terminal:** *Links…* in the ⋮ menu lists the web addresses in the terminal, to open in the browser or copy. Long ones that a program such as Claude Code broke over several lines are put together, also within a pane of zellij, and so are links that are hidden behind a text.
- A connection that dies without a word during a file transfer is noticed after a minute of silence, instead of when the phone's network gives up, which can take a quarter of an hour.
- Word suggestions: a question you type yourself, such as "the token: …", is told from a password prompt also when the screen lags behind, and a password that begins with a colon no longer turns the suggestions on.
- Deleting a host also deletes what was remembered for it (text size, width, last folder, message).

## 1.6.7 (2026-12-24)

- **The keyboard suggests and completes words in the terminal**, and takes swiped words on Android. What you write still goes to the server letter by letter, as you type it; a word you pick takes the place of the letters before it. On Android the keyboard is asked to change nothing by itself. Turn it off with *Word suggestions* in the terminal's ⋮ menu if a program does something at each key, such as vim. On iPhone it starts off, because iPhones only suggest words together with autocorrection. There are none at the usual prompts for a password, passphrase or code, which the app knows by their words; turn them off yourself for others. The keyboard is always asked not to learn from what you type in the terminal.
- **The keyboard button follows a floating keyboard**, as some phones show when held sideways: closing it with its own key now turns the button off too, and a keyboard that you make float stays open. Needs Android 11 or later.
- The files of a release now have the version in their names, as in `pocket-ssh-1.6.7.apk`, since a phone may refuse a new file with the name of an older one. The address that always led to the latest `pocket-ssh.apk` ends with this: use the Releases page.

## 1.6.6 (2026-12-22)

- **The licence is now BSD 3-Clause** instead of MIT. You may still use, change and share the app freely; new is that the authors' names may not be used to promote products made from it without permission. Versions up to 1.6.5 stay under the MIT License, and so does the app's copy of xterm.dart.
- **The two small boxes at the bottom left in Claude Code are gone.** Claude Code marks its mode with triangles that phone fonts don't have (U+23F4 to U+23F7); the app now draws them itself, as it does the arrows in zellij's bars.
- When a connection drops in the middle of a character, no stray `�` shows after the message about it.

## 1.6.5 (2026-12-22)

- **The arrows in zellij's bars are drawn, instead of small boxes.** Zellij puts Powerline separators between its tabs and key hints: characters that only fonts patched for terminals have, so phones showed a box for each. The app now draws them itself (U+E0B0 to U+E0BF: arrows, half circles and slants, solid and thin, as tmux themes, shell prompts and vim's status lines use too), filling the cell exactly at any text size. Other icons from patched fonts still need such a font.
- When the network dies while the server is opening the shell after a login, coming back to the app starts a new attempt once the server has been silent for 30 s more. Before, it always waited out the 60 s limit.
- When a connection drops in the middle of an escape sequence, such as one of zellij's messages or a window title, *Connection closed* starts on a line of its own, and nothing of it is lost.

## 1.6.4 (2026-12-22)

- **No more stray text in zellij.** Zellij sends the terminal it runs in a message for an outer zellij (a "device control string" holding the session name); the app's terminal didn't know such strings and printed their contents, a line like `26661nChUKEGRpbGlnZW50…`, until zellij drew over it. Device control strings (including Sixel images), and the related application, privacy and start-of-string strings (`ESC P`, `ESC _`, `ESC ^`, `ESC X`), are now read and dropped, as other terminals do, even when split across network packets, and quickly even for a large image. One interrupted by another escape sequence, or cancelled, does not hide what follows it.

## 1.6.3 (2026-12-21)

- Getting the focus back (from Control Center or the notification shade, say) checks the connection within 5 s even when the regular check, which gives the server 15 s, is already under way. Before, a connection that died meanwhile could take up to about 15 s to be noticed.
- A login that got through and is waiting for the server to open the shell (login scripts, a slow systemd-logind, quiet meanwhile) is no longer started again when you come back to the app. Its own 60 s limit still applies.
- Coming back and leaving again within a few seconds no longer starts a new connection attempt while the app is away; it is looked at again when you're back.

## 1.6.2 (2026-12-21)

- **Messages put back after a drop are exactly the ones the server hadn't confirmed.** Each message from the compose bar is now confirmed on its own. Before, a confirmation for one message could arrive just as you sent the next and count for both, so the next one wasn't put back if the connection then died; or a message that had arrived came back with a later one, and sending them again repeated it.
- **In split screen, a dead connection is reconnected by itself** while the app is on screen with another app focused. Before, it waited until you touched the app. Focusing the app again (or coming back from Control Center, the notification shade or the app switcher) checks the connection at once, and reconnects at once if it is down, even after the automatic retries ran out.
- Coming back to the app while a connection attempt that started before you left has hung (more than 10 s old, and nothing from the server for 5 s after you're back) starts a new one, instead of waiting out the 30 s login timeout. A login that is only slow, still hearing from the server, goes on, and getting the focus back (the notification shade, split screen) never starts one again.
- Tapping Send again while a message is still going out (its Enter follows the text a moment later) leaves the second message in the compose bar, instead of joining both on one line.
- Text inserted without Enter (a long press on Send) that is put back after a drop comes with a note: if it did arrive, it may still be on the program's input line, so sending it again would double it. The message about put-back text stays up long enough to read.
- Leaving a terminal no longer says your message is back in the compose bar you are leaving.

## 1.6.1 (2026-12-21)

- **A connection that died is noticed while you look at it.** When the phone changes network while connected, the old connection can die without anything saying so; the terminal then sat *connected* but frozen for minutes. Now, while the app is on screen, a connection the server has sent nothing over for 10 s is asked for a reply. If nothing at all arrives for 15 s more, the app says so (*The server stopped answering.*) and reconnects: within about half a minute. A connection that is only slow, such as one busy carrying a build's output over a weak signal, keeps delivering something and is left alone. No verdict is taken while that session is transferring a file, or while the app is off screen (in split screen it is on screen), where the replies just keep the connection from being forgotten. Without zellij or tmux on the server, a program running when a connection is closed this way ends, as with any dropped connection; zellij or tmux keep it running.
- **Messages sent just before the connection died are put back in the compose bar** (ahead of any new draft) when the server hadn't yet confirmed it got them, so a long message isn't lost, even if you sent another after it. The same when you disconnect a connection that seems stuck.
- **Automatic reconnects end when the login works but the shell doesn't stay.** A server that ends the shell at once (a startup command run with `exec`, such as `exec zellij attach main` after a reboot lost the session, or a server that allows one command only) made the app log in and reconnect over and over, without end. A login still starts the retries over, except after a shell that ended by itself within 30 s of the last one: then they run out after six tries, and Enter or ⟳ tries again. Connections the network drops soon after the login (walking between Wi-Fi and mobile data) are retried as before.
- **An encrypted key's passphrase is asked once per session**, not on every reconnect, when it isn't saved with the host. Like a typed password, it is kept only in memory while the session is open, and forgotten when you change the host's key.
- A password, passphrase or host key dialog goes away when its connection does (the server gave up on the login meanwhile), instead of staying on screen for a connection that is gone, even if it opened while you were in another app. The keyboard closes with it, so the rest of a password being typed doesn't go on into the compose bar.
- **Send in the compose bar reconnects** a disconnected session, instead of only saying *Not connected*. The message stays in the compose bar: send it once connected.
- When the app and the server have no key exchange or cipher in common, the message says so (*Could not set up a secure connection: No matching key exchange algorithm.*) instead of *Login did not complete*.

## 1.6.0 (2026-12-21)

- **Several connections open at once.** Back from a terminal now goes to the host list and leaves the session open: connected, and reconnecting by itself as before. Open another host from the list. The open sessions are listed at the top, with how each connection is doing: tap one to go back to it (tapping a host whose session is open does the same). A session that is disconnected connects again when you go to it this way, or from the sessions button. Once two are open, the sessions button in the terminal's top bar switches between them. Close a session with ✕ in the list, or *Close session* in the ⋮ menu.
  - A session in the background keeps running. When its program rings the bell (an agent waiting for you), the phone vibrates and the session is marked *waiting for you* in the list and on the sessions button.
  - Typing, the keyboard and messages belong to the session on screen. A session in the background isn't resized when the keyboard opens over another, so zellij doesn't redraw it over the network for nothing.
  - A session in the background that needs an answer (a password, or a changed host key, when it reconnects) is marked *waiting for you* and asks when you open it, so it never takes over the session you're typing in. If the server gives up on the login meanwhile, the question is dropped. *Files* asked for from the list while a session is still logging in open when you go to it, not over what you are doing.
  - *Keep screen on* stays per host: the screen stays on while any open session wants it, or a file transfer is running in one.
  - Editing a host whose session is open applies to that session from its next connection (a new startup command, for example). A connection under way finishes with the settings it started with.
  - Back from the host list with sessions open asks before closing them. To keep them open, switch apps with Home instead.
- **Reconnecting on a flaky network:**
  - A reconnect attempt cut off in the middle of the login (switching between Wi-Fi and mobile data, a server still booting) no longer ends the automatic reconnects: they go on. A server that closes the connection on purpose after too many failed logins is not retried (that would only fail again), and its reason is shown.
  - A login the server never finishes is given up after 30 s (and a session it never opens after the login, 60 s more) and retried, instead of staying *connecting…* for many minutes. Time spent answering a question (a password, a host key) doesn't count: the server gets the whole 30 s again once you've answered. A host key you turn down is never retried by itself.
  - While an attempt has been connecting for more than 10 s, Enter, ⟳ or tapping the session starts a new one. Enter, ⟳, tapping the session and *Files* from the list all start a new series of automatic retries.
- In zellij, the first swipe after zellij was left and re-entered in the middle of a swipe no longer scrolls the wrong way.

## 1.5.0 (2026-12-21)

- **The keyboard opens only when you ask for it.** Tap the keyboard button in the top bar to show it, and again to hide it; the button is lit while the keyboard is up. Tapping, long-pressing, selecting or scrolling the terminal, the keys row, connecting and reconnecting never bring it up any more. If you close it with the back gesture, the button follows. Tapping into the compose bar still opens it, and a Bluetooth keyboard types into the terminal while the on-screen one is hidden.
  - While you write in the compose bar, you can scroll the terminal to re-read the agent's answer without losing the keyboard.
- **Scrolling in zellij, tmux and vim works, at the speed of your finger.** In a program that has the mouse on, a swipe is sent as mouse-wheel scrolling. Before, it often did nothing: once the shell had some scrollback, the swipe got stuck on the terminal's own (empty) scrollback, and when it did get through it was sent as Shift+wheel, which tmux ignores. Now one wheel step goes out per three lines of finger travel, so the text follows the finger instead of racing ahead, and a fling keeps going.
  - Scrolling keeps working after the phone switches between light and dark mode (many do so by themselves at sunset) or the display size changes. Before, swipes stopped reaching the program until the keyboard was toggled: a bug in the terminal library, fixed in the copy of it the app now carries.
  - The first swipe after leaving and re-entering zellij or vim (detach and attach, quit and reopen), or after a pinch, scrolls a step the right way, instead of jumping by everything scrolled before. Also fixed in that copy.
  - Touching the screen to stop a fling, or the start of a swipe, is no longer sent as a click (which in zellij could select text or switch panes). A real tap still is: tap a zellij pane or tab to focus it.
  - Programs without the mouse (less, vim by default, tmux with `mouse off`) get no arrow keys from a swipe, as before: in tmux or screen those would reach the shell or the agent and change what's on its prompt line. The first such swipe tells you to use PgUp and PgDn, or to turn the mouse on (tmux: `set -g mouse on`).
- **Wide output:**
  - **Pinch** with two fingers to zoom the text. The new size shows while you pinch and is applied when you lift your fingers, so zellij redraws once, not at every step. Remembered per host.
  - **Terminal width** in the ⋮ menu: make the terminal at least 80, 100, 120 or 160 columns wide, wider than the phone, and swipe sideways to pan. zellij and tmux lay out their panes for that width. When you type, the view pans back to the cursor. Remembered per host; *Fit the screen* is the default.
- A **scroll bar** shows where you are in the scrollback (drag it to jump), and a **jump to the end** button appears when you've scrolled up.
- **Look and feel:**
  - The app takes the icon's teal and navy colours.
  - The keys row is taller (48 dp touch targets, the whole height of the row reacts), its keys are grouped, and sticky Ctrl and Alt are outlined, and filled while on. PgUp, PgDn and Del repeat when held, like the arrows.
  - The top bar shows a countdown while it waits to reconnect, and the width when the terminal is wider than the screen. The compose and keyboard buttons look on while they are on.
  - Messages in the terminal appear above the keys row instead of covering it.
  - Empty screens (no hosts, no trusted keys, an empty folder, no connection to the files) say what to do next; with no hosts yet, *Add host* and *Quick connect* are right there.
- Mouse clicks are reported on the right row in programs that use the oldest mouse encoding, and wide terminals report clicks past column 95 correctly there.
- A tap while you're scrolled back through the output is a plain tap, not a click on the program's top row. A Bluetooth mouse's wheel is reported at the cell under its pointer, so zellij scrolls the pane you point at.

## 1.4.0 (2026-12-20)

- **One signing key for every release.** Until now each APK was signed with a different throwaway key, so Android refused to install a new version over the old one. From 1.4.0 on, releases are signed with one stable key (kept in the repository's secrets, checked by CI), so updates install over the previous version and keep your hosts. **Coming from an earlier APK, uninstall it once before installing 1.4.0**, then add your hosts again.
- **An app icon of its own**: a jeans pocket holding a terminal prompt, also as an adaptive icon and as an Android 13 themed (one-colour) icon.
- On Android, saved hosts and keys are left out of Google's cloud backups (they couldn't be decrypted on another phone anyway).
- **Ready for F-Droid and Google Play**: store listing (title, descriptions, icon, feature graphic, five screenshots rendered from the real screens, changelog), a privacy policy ([PRIVACY.md](PRIVACY.md)) and a draft F-Droid build recipe.

## 1.3.1 (2026-12-20)

- **Files: recovering from a connection that went silent.** When the phone switches networks (Wi-Fi to mobile data, say), the connection can go quiet without dropping, and SSH may take many minutes to notice. Before, the file browser then waited on it: Retry kept spinning. Now:
  - opening the browser or a folder gives up after 20 seconds and offers Retry;
  - when the server stops answering, the file browser asks the terminal to check the connection (not while a file is being transferred, when a slow answer is normal on a slow link). If the server doesn't reply within 5 seconds, the terminal reconnects (with auto-reconnect on), and Retry continues on the new connection.

## 1.3.0 (2026-12-19)

- **Files over SFTP**: open *Files (SFTP)* from the terminal's ⋮ menu or from a host's menu in the list. It uses the terminal's connection, so there is no second login.
  - Browse folders (folders first, sizes and dates, hidden files on request), go up, go to any path (`~` works), back to the home folder. It reopens in the folder you were last in.
  - **Upload** one or more files from the phone. You are asked before a file on the server is replaced. The file is written under a temporary name and only takes the real name once it is complete, so a dropped connection or Cancel never leaves a half-written file where an agent might read it, and never destroys the file being replaced. (Only in a folder where you may change a file but not add one is the file written in place, as before.) A replaced file keeps its permissions (a script stays executable), and replacing through a symlink updates the file the link points to.
  - **Download**: on Android straight into a folder you choose; on iPhone through the share sheet (*Save to Files*). *Share…* sends a file to another app.
  - **Copy path** of a file or folder, to paste into a message to an agent. After an upload, the snackbar offers it too.
  - New folder, rename, delete (files, and empty folders).
  - A progress bar with Cancel, which works at once even on a stalled connection. The screen stays on during a transfer, so the phone locking doesn't stop it, and coming back to the app no longer runs a connection check that could cut a slow transfer. If the server stops answering while an upload is being put in place, the app stops waiting after 30 seconds instead of showing "Finishing…" until the connection times out.
  - If the terminal reconnects while the file browser is open, the browser offers Retry and continues on the new connection.
- Secure storage updated to `flutter_secure_storage` 10. On Android it moves saved hosts, passwords and keys to its new encryption the first time the app starts; nothing to do.
- Uses Flutter's `material_ui` package in place of the deprecated `package:flutter/material.dart`. Nothing changes on screen.
- After an automatic reconnect, the terminal no longer takes the keyboard while another screen covers it.
- `pubspec.lock` is now committed, so releases are built with exactly the library versions that were tested.
- Tests: widget tests of the screens, and SFTP tests against a real local SSH server (dropped connections, a frozen server, cancel), also run in CI.

## 1.2.0 (2026-12-19)

- **Keep screen on**: a per-host option, also in the terminal's ⋮ menu. While it is on, the screen stays awake as long as the session is open or reconnecting by itself, so you can watch an agent work. It turns off again when the session ends or the app goes to the background.
- A generated or pasted private key is no longer lost when a host is saved with password login chosen.
- Release files now come with `SHA256SUMS.txt`.

## 1.1.0 (2026-12-19)

First public release of Pocket SSH, a free SSH terminal for Android and iPhone.

- Saved hosts; password and key login; Ed25519 key generation; host-key checks.
- xterm-256color terminal with an extra-keys row (Esc, Tab, ⇧Tab, sticky Ctrl/Alt, arrows, F1–F12).
- Startup command per host (zellij/tmux/screen presets).
- Automatic reconnection.
- A compose bar for talking to Claude agents, with dictation.
- Vibration on the terminal bell.
