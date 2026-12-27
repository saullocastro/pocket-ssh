# Pocket SSH

A free, open-source SSH terminal for **Android and iPhone**, in the spirit of PuTTY.
One Flutter codebase, no ads, no accounts, no tracking: everything stays on your phone.

## Features

- **Saved hosts**: name, address, port and username, like PuTTY's saved sessions. Plus ⚡ *Quick connect* (`user@host:port`).
- **Password login**: saved, or asked for each time. Keyboard-interactive logins work too, including one-time codes.
- **Key login**: paste an OpenSSH or PEM private key (Ed25519, ECDSA or RSA, encrypted or not), or **generate an Ed25519 key** in the app and copy its public key into the server's `~/.ssh/authorized_keys`.
- **Host key checks**: the app asks you to trust a server the first time you connect, and warns you loudly if the server's key changes later (possible man-in-the-middle). You can review and forget trusted keys.
- **Full terminal** (xterm-256color): works with vim, htop, tmux, nano and mc. You also get colours, mouse support, scrollback, resizing and window titles.
- **The keyboard only when you want it**: the on-screen keyboard opens and closes with its button in the top bar, never because you tapped or scrolled. A Bluetooth keyboard types into the terminal while it's hidden.
- **Word suggestions** from the phone's keyboard, in the terminal itself: what you type goes to the server at once, and a word you pick or swipe takes the place of the letters before it. None at the usual password prompts, and *Word suggestions* in the ⋮ menu turns them off (on iPhone, on).
- **Made for touch**:
  - Swipe through the scrollback, with a scroll bar to drag and a button to jump back to the end.
  - In zellij, tmux or vim with the mouse on, a swipe scrolls the program at the speed of your finger, and a tap clicks (focus a zellij pane or tab).
  - Pinch to zoom the text. For wide output (tables, logs, panes side by side), make the terminal wider than the screen and pan sideways.
- **Extra keys row**: Esc, Tab, sticky **Ctrl** and **Alt**, arrows, PgUp, PgDn and Del that repeat when held, Home, End, F1–F12 and common symbols.
- **Several connections open at once**: Back from a terminal goes to the host list and leaves the session open. Open sessions are listed at the top; a button in the terminal switches between them, and marks the one whose program rang the bell (an agent waiting for you).
- **Built for long-running sessions in zellij, tmux or screen**:
  - A per-host **startup command** with one-tap presets, so every login lands back in your session (`zellij attach --create main`).
  - **Automatic reconnection** when the network drops and when you return to the app, which then re-attaches through the startup command. If the phone closed the app meanwhile, the sessions that were open are opened again.
  - **Keep screen on**, a per-host option (also in the terminal's ⋮ menu), so the screen stays awake while you watch a session.
- **Files over SFTP**: browse the server's folders, upload from the phone, download to the phone or share, rename, delete, new folder, and *Copy path* to paste into a message to an agent. Uses the terminal's connection, so there is no second login. If the server stops answering (after a network switch, say), it has the terminal check the connection and reconnect.
- **Compose bar** for writing to command-line agents such as Claude Code. It's a normal text box with autocorrect and voice dictation. A multi-line message goes in as one paste, followed by Enter. Hold the send button to insert the text without Enter. The paperclip attaches a photo or a file: it is uploaded, and its path put in the message. A message you haven't sent is still there after the phone closed the app.
- The phone **vibrates on the terminal bell**, for example when an agent is waiting for you.
- **Links**: *Links…* in the ⋮ menu lists the web addresses in the terminal, to open or copy, also those broken over several lines.
- **Copy and paste**: long-press to select (drag on for more) and tap *Copy*. Lines that Claude Code broke only to fit the screen are mostly joined again. What you select in zellij or tmux goes to the phone's clipboard too (and in vim, if it is set up to copy through the terminal, OSC 52).
- A font size and terminal width remembered for each host.
- Secrets are kept in the **iOS Keychain** and, on Android, encrypted with a key held in the **Android Keystore**.

Built on [dartssh2](https://pub.dev/packages/dartssh2) (a pure-Dart SSH client) and [xterm.dart](https://github.com/TerminalStudio/xterm.dart) (a copy with nine changes is in `third_party/xterm/`).

## Get the app

### Android: ready-made APK
Download `pocket-ssh-X.Y.Z.apk` from the [latest release](https://github.com/saullocastro/pocket-ssh/releases/latest).
Every push to `main` also builds an APK in GitHub Actions: open **Actions → Build → latest run → Artifacts → pocket-ssh-android**.
Open the APK on your phone. Android asks you to allow installs from that source.
Releases from 1.4.0 on are signed with one key, so each new version installs over the previous one and keeps your hosts. An APK from 1.3.1 or earlier was signed with a different, throwaway key each time: uninstall it once before installing 1.4.0 (then add your hosts again).

### iPhone
Apple only allows apps that are signed. These are the free ways to sign it:

1. **With a Mac (free Apple ID)**: build it yourself, as described below, and run it on your iPhone from Xcode. A free Apple ID signs the app for 7 days. After that, run it again from Xcode.
2. **Without a Mac**: download `pocket-ssh-X.Y.Z-unsigned.ipa` from the [latest release](https://github.com/saullocastro/pocket-ssh/releases/latest), or run the workflow by hand under **Actions → Build → Run workflow** and take `pocket-ssh-ios-unsigned` from its artifacts. Then sideload it with a tool such as AltStore or Sideloadly, which signs it with your free Apple ID (also 7 days).
3. **App Store / TestFlight**: requires an Apple Developer account ($99/year). See *Publishing* below.

## Build it yourself

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) 3.47 or newer (CI uses 3.50.3) and Python 3. For Android you also need Android Studio (or the Android SDK). For iPhone you need a Mac with Xcode.

```bash
git clone https://github.com/saullocastro/pocket-ssh.git
cd pocket-ssh
python3 tool/setup_platforms.py   # creates android/ and ios/ and sets permissions
flutter pub get

flutter run                       # run on a connected phone or emulator
flutter build apk --release       # Android APK → build/app/outputs/flutter-apk/
flutter build ios --release       # iPhone (then archive/sign in Xcode)
```

`tool/setup_platforms.py` runs `flutter create` and then makes these changes:
- It adds the Android `INTERNET` permission. Without it, release builds can't open connections.
- It sets the app name to "Pocket SSH".
- It adds the iOS local-network permission text, which you need for servers on your LAN.
- It keeps the app's data out of Android's backups.
- It lets Android tell the app about the keyboard: whether one is open, and which one it is.
- It sets up the icon and, if there is a key, the signing.

The library versions stay those of `pubspec.lock`.

Tests: `flutter test`. The SFTP tests also run against a local SSH server when `POCKET_SSH_TEST_PYTHON` points to a Python that has [asyncssh](https://pypi.org/project/asyncssh/), for example `python3 -m venv .venv && .venv/bin/pip install asyncssh && POCKET_SSH_TEST_PYTHON=.venv/bin/python flutter test`.

## Using it

1. Tap **Add host**. Fill in the host name or IP, the port and the username, then choose **Password** or **Private key**.
2. For key login, the steps are:
   1. Tap **Generate new key**. The public key is copied to the clipboard.
   2. Add that line to `~/.ssh/authorized_keys` on the server, for example: `echo 'ssh-ed25519 AAAA… you@pocket-ssh' >> ~/.ssh/authorized_keys`.
3. Tap the host to connect. The first time, the app shows the server's fingerprint. To check it, run this on the server: `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`.
4. In the terminal:
   - Tap the **keyboard button** in the top bar to show the keyboard, and again to hide it. Tapping the terminal doesn't open it, so you can scroll and read without the keyboard popping up.
   - Tap **Ctrl** and then a letter for control keys, for example Ctrl then C.
   - Swipe up and down to scroll back. Drag the scroll bar on the right to jump, or tap ⇊ to go back to the end.
   - Pinch with two fingers to make the text bigger or smaller.
   - For wide output, choose **⋮ → Terminal width** and pick, say, 120 columns: the terminal gets wider than the screen and you swipe sideways to pan.
   - Long-press to select text, drag on for more, and tap **Copy**. Paste from the **⋮** menu.
   - Tap ← to go back to the host list: the session stays open, listed under *Open sessions*. Connect to another host, then switch between the sessions with the sessions button at the top of the terminal. **⋮ → Close session** (or ✕ in the list) ends one.

### With zellij and Claude agents

The use this app was designed around is checking in on Claude agents running in zellij on remote computers, by text.

- **Set up the host:** put `zellij attach --create main` in its *Startup command* (tap the **zellij** chip), and leave *Reconnect automatically* on. Every connection, including automatic reconnects, then lands back in the same zellij session.
- **Make zellij fit a phone screen:** a compact layout leaves more room for the agent. Run this on the server: `zellij options --simplified-ui true --pane-frames false`. You can also add `simplified_ui true` and `pane_frames false` to `~/.config/zellij/config.kdl`.
- **Talk to the agent:** open the compose bar with ✎ in the top bar. Type or dictate, then tap send. The extra-keys row has the keys Claude Code uses most:
  - **Esc** interrupts the agent.
  - **⇧Tab** switches modes.
  - **Ctrl** then **C** cancels.
- **Use zellij keys:** tap **Ctrl** and then a letter, for example **Ctrl** then **p** for pane mode or **Ctrl** then **t** for tab mode. Tap **Alt** and then an arrow to move between panes, or tap a pane to focus it. Swiping the terminal scrolls the zellij pane under your finger through its scrollback.
- **Panes side by side:** choose **⋮ → Terminal width → 160 columns**, and zellij lays out two 80-column panes; swipe sideways to look from one to the other. Or pinch the text smaller.
- **With tmux instead of zellij:** turn its mouse on (`set -g mouse on` in `~/.tmux.conf`) so that swiping scrolls. Without it, swipes do nothing in tmux; use **PgUp** and **PgDn** (Ctrl+b then PgUp enters tmux's scrollback).
- **Several machines:** connect to each from the list; ← goes back to the list without closing anything. When an agent on another machine rings the bell, the phone vibrates and the sessions button lights up; tap it to switch.
- **Watch an agent work:** turn on *Keep screen on* for the host, or in the ⋮ menu of the terminal, so the phone doesn't lock while you read along.
- **Show the agent a picture or a file:** tap the paperclip in the compose bar and pick it. It goes to `~/pocket-ssh-files` on the server, and its path into your message. Claude Code asks before it reads files outside its project; to allow this folder for good, add `"Read(~/pocket-ssh-files/**)"` to `permissions.allow` in `~/.claude/settings.json`. The files stay there until you delete them.
- **Put files elsewhere, or fetch them:** in the terminal's ⋮ menu choose *Files (SFTP)*, open the folder, tap **Upload**, then **Copy path** in the snackbar and paste it into your message. To fetch a result, tap the file and choose *Download to phone* (Android) or *Save or share…* (iPhone).
- **Get notified:** to make your phone vibrate when an agent needs you, set Claude Code's notifications to the terminal bell. Run `/config` and set the notification channel to `terminal_bell`.

**Note:** iOS pauses apps in the background, so the connection usually drops a little after you switch away. When you come back, the app reconnects by itself (with *Reconnect automatically* on), or press Enter. To keep your work running, use zellij, tmux or screen on the server.

## Publishing (optional)

The store listing is ready in `fastlane/metadata/android/en-US/`: title, short and full description, icon, feature graphic, five screenshots and a changelog per version code. F-Droid and Google Play both read this layout. The privacy policy is [PRIVACY.md](PRIVACY.md).

- **F-Droid**: free, and the app has no proprietary dependencies. A draft build recipe is in `tool/fdroid/`; its header says how to submit it to [fdroiddata](https://gitlab.com/fdroid/fdroiddata). F-Droid builds the app from source and signs it with its own key.
- **Google Play**: one-time $25 developer fee. Build an app bundle with `flutter build appbundle` (signed with the release key, see *Releasing*), upload it with the listing above, and link PRIVACY.md as the privacy policy. With Play App Signing, Google signs the app with its own key unless you give it this release key; with Google's own key, installs from Play and the GitHub APK can't update each other.
- **App Store**: $99/year Apple Developer Program ([guide](https://docs.flutter.dev/deployment/ios)).

## Project layout

```
lib/
  main.dart                     app and theme
  models/host.dart              saved host profile and quick-connect parsing
  services/store.dart           secure storage of hosts and trusted host keys
  services/keys.dart            Ed25519 key generation and public-key export
  services/sessions.dart        the sessions open at the same time
  screens/home_screen.dart      host list and open sessions, kept alive together
  screens/host_list_screen.dart host list, quick connect
  screens/host_edit_screen.dart add/edit host, key tools
  screens/terminal_screen.dart  SSH connection, host-key checks, terminal
  screens/known_hosts_screen.dart
  screens/sftp_screen.dart      file browser and transfers
  services/remote_files.dart    SFTP operations, paths, progress
  services/attachments.dart     files picked for a message, on their way to the server
  services/links.dart           the web links in the terminal
  widgets/extra_keys.dart       Esc/Tab/Ctrl/Alt/arrows row
  widgets/touch_terminal.dart   taps, swipes, pinch and sideways panning
  widgets/empty_state.dart      what an empty screen shows
  theme.dart                    the app's colours (from the icon)
  version.dart                  version shown in the About dialog
third_party/xterm/              xterm.dart (terminal emulator) with five changes, see its README
tool/setup_platforms.py         creates android/ and ios/, with the icon and signing setup
tool/make_icon.py               draws the icon and store graphics (assets/icon, fastlane/)
tool/screenshots/               renders the store screenshots from the real screens
tool/fdroid/                    draft F-Droid build recipe
tool/release-cert-sha256.txt    the release signing certificate's SHA-256
fastlane/metadata/android/      store listing (F-Droid, Google Play)
tool/release_notes.py           release notes from CHANGELOG.md
.github/workflows/build.yml     CI: tests, APK, unsigned IPA, releases
CHANGELOG.md                    what changed in each version
```

### Releasing
A version bump on `main` is the release. Bump `version:` in `pubspec.yaml`, `lib/version.dart` and `CITATION.cff`, add a `## X.Y.Z (date)` section at the top of `CHANGELOG.md`, and push to `main` (a test checks that these agree).
CI then builds both apps, creates the tag `vX.Y.Z` and publishes the GitHub Release with `pocket-ssh-X.Y.Z.apk`, `pocket-ssh-X.Y.Z-unsigned.ipa` and `SHA256SUMS.txt`. For a new version code, also add `fastlane/metadata/android/en-US/changelogs/<code>.txt` (at most 500 characters).

The APK is signed with the release key, which lives only in the repository's Actions secrets: `ANDROID_KEYSTORE_BASE64` (the PKCS12 keystore, base64), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`. CI uses the key only for release builds, refuses to release without it, and checks that the APK's certificate matches `tool/release-cert-sha256.txt`. Keep a backup of the key outside GitHub: secrets can't be read back, and without the key, updates can't install over the released app. Other builds (pushes, pull requests, manual runs) sign with a throwaway key, so their APKs don't install over the released app.

## Authors

- **Claude** (Anthropic): implementation.
- **Saullo G. P. Castro**: conceptualisation and requirements definition.

## License

[BSD 3-Clause](LICENSE). Versions up to 1.6.5 were released under the MIT License. The copy of xterm.dart in `third_party/xterm` has its own [MIT License](third_party/xterm/LICENSE).
