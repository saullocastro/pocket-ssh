# Changelog

Newest first. Each `## X.Y.Z (date)` section becomes the notes of the GitHub Release for `vX.Y.Z`.

## Unreleased

- Uses Flutter's `material_ui` package for the Material widgets, in place of the deprecated `package:flutter/material.dart`. Nothing changes on screen.
- Widget tests of the host list, About dialog, host form and terminal view.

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
