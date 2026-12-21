# Privacy policy

Pocket SSH collects no data. It has no ads, no accounts, no analytics and no tracking, and it sends nothing to its authors or to anyone else.

- **What the app connects to:** only the SSH servers you enter, on the addresses and ports you choose.
- **What it stores, on your phone:** your saved hosts, passwords and private keys, the server keys you trust, and settings such as the font size and the last folder opened in the file browser.
  - On Android they are encrypted with a key held in the Android Keystore, and left out of Google's cloud backups. Uninstalling the app deletes them.
  - On iPhone they are kept in the iOS Keychain. iOS may keep Keychain items after the app is uninstalled; they are used again if you reinstall it. They are not synced through iCloud Keychain, but like other Keychain items they can be part of the phone's encrypted backup.
- **Files:** a file you choose to upload goes only to your server. A file you download goes to the folder you pick or, on iPhone, to the share sheet. A copy may stay in the app's temporary folder until the next time you open the file browser.
- **Clipboard:** the app copies to the clipboard only when you tap *Copy*, and reads from it only when you tap *Paste*.
- **Permissions:** network access to reach your servers, and keeping the screen on, which you can turn on per host.

The source code is public: https://github.com/saullocastro/pocket-ssh. Questions: open an issue there.
