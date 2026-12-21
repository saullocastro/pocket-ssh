# Changelog

Newest first. Each `## X.Y.Z (date)` section becomes the notes of the GitHub Release for `vX.Y.Z`.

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
