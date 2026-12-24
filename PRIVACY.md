# Privacy policy

Pocket SSH collects no data. It has no ads, no accounts, no analytics and no tracking, and it sends nothing to its authors or to anyone else.

- **What the app connects to:** only the SSH servers you enter, on the addresses and ports you choose.
- **What it stores, on your phone:** your saved hosts, passwords and private keys, the server keys you trust, a message you are still writing to a saved host, which sessions were open, and settings such as the font size and the last folder opened in the file browser. Deleting a host deletes what is stored for it, except the server key you trusted, which you can remove under *Trusted host keys*.
  - On Android they are encrypted with a key held in the Android Keystore, and left out of Google's cloud backups. Uninstalling the app deletes them.
  - On iPhone they are kept in the iOS Keychain. iOS may keep Keychain items after the app is uninstalled; they are used again if you reinstall it. They are not synced through iCloud Keychain, but like other Keychain items they can be part of the phone's encrypted backup.
- **Links:** a web address in the terminal is opened, in your browser, only when you tap it in the list of links.
- **Files:** a file you choose to upload or attach goes only to your server. A file you download goes to the folder you pick or, on iPhone, to the share sheet. A copy may stay in the app's temporary folder until the next time you open the file browser or the app.
- **Clipboard:** the app copies to the clipboard when you tap *Copy* (or *Copy path*, *Copy link*, *Copy public key* and the like), and when a program in the session on screen hands over text to copy, as zellij, tmux and vim do with what you select in them; it then shows what was copied. It reads from the clipboard only when you tap *Paste*; a program on the server cannot ask for what is there.
- **Permissions:** network access to reach your servers, and keeping the screen on, which you can turn on per host.

The source code is public: https://github.com/saullocastro/pocket-ssh. Questions: open an issue there.
