# Changelog

Newest first. Each `## X.Y.Z (date)` section becomes the notes of the GitHub Release for `vX.Y.Z`.

## 1.3.0 (2026-12-19)

- **Files over SFTP**: open *Files (SFTP)* from the terminal's ⋮ menu or from a host's menu in the list. It uses the terminal's connection, so there is no second login.
  - Browse folders (folders first, sizes and dates, hidden files on request), go up, go to any path (`~` works), back to the home folder. It reopens in the folder you were last in.
  - **Upload** one or more files from the phone. You are asked before a file on the server is replaced. A cancelled upload leaves no half-written file.
  - **Download**: on Android straight into a folder you choose; on iPhone through the share sheet (*Save to Files*). *Share…* sends a file to another app.
  - **Copy path** of a file or folder, to paste into a message to an agent. After an upload, the snackbar offers it too.
  - New folder, rename, delete (files, and empty folders).
  - A progress bar with Cancel. The screen stays on during a transfer, so the phone locking doesn't stop it.
- Secure storage updated to `flutter_secure_storage` 10. On Android it moves saved hosts, passwords and keys to its new encryption the first time the app starts; nothing to do.
- Uses Flutter's `material_ui` package in place of the deprecated `package:flutter/material.dart`. Nothing changes on screen.
- Tests: widget tests of the screens, and SFTP tests against a real local SSH server, also run in CI.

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
