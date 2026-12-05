# VaultKey App (Android · iOS · Web)

Multi-platform packaging of the VaultKey web app. One Flutter project runs the **same** VaultKey
UI on every platform:

| Platform | How it runs |
| --- | --- |
| Android | Flutter app with a native WebView showing the bundled web app (works offline) |
| iOS | Same Flutter app (WKWebView) |
| Web | The bundled web app as a static site (`tool/build_web.sh`) |

**Try it in a browser:** https://adarshkdl.github.io/vaultkey-web/ (the web app, hosted on
GitHub Pages from [adarshkdl/vaultkey-web](https://github.com/adarshkdl/vaultkey-web)).

The original web project ([adarshkdl/vaultkey-web](https://github.com/adarshkdl/vaultkey-web),
checked out next to this one as `../Password Manager`) is the source of truth and is **only read** —
this project never writes to it. To set up both side by side:

```
git clone https://github.com/adarshkdl/vaultkey-app.git "VaultKey App"
git clone https://github.com/adarshkdl/vaultkey-web.git "Password Manager"
```

## Layout

```
lib/main.dart             Flutter shell: WebView, Android back button, clipboard bridge,
                          external links, status bar / safe area, backup file save / share / pick
web_app/                  Copy of the built web app (index.html, dist/, assets/) — generated
tool/sync_web_app.sh      Copies the built web app in from ../Password Manager
tool/build_web.sh         Produces build/web (static web version)
branding/                 App icon sources (1024 px)
android/  ios/            Native platform projects
test/widget_test.dart     Checks the web app is bundled correctly
```

## Updating after changing the web app

```
cd "../Password Manager" && node build.mjs     # build the web app
cd "../VaultKey App"     && tool/sync_web_app.sh
```

`sync_web_app.sh` warns if a new asset folder needs adding to `pubspec.yaml`.

## Running and building

```
flutter run                         # on a connected phone or running emulator
flutter build apk --release         # Android APK  → build/app/outputs/flutter-apk/app-release.apk
flutter build appbundle --release   # Play Store bundle (.aab)
flutter build ipa                   # iOS (needs an Apple developer account / signing in Xcode)
tool/build_web.sh                   # Web → build/web
flutter test                        # bundling checks
```

Release builds are currently signed with the debug key (fine for installing on your own phone).
Before publishing to the Play Store, create an upload key and configure signing in
`android/app/build.gradle.kts` (see https://docs.flutter.dev/deployment/android).

App icons: edit `branding/app_icon.png` / `branding/app_icon_foreground.png`, then run
`dart run flutter_launcher_icons`.

## Notes

- Vault data is stored on each device (the app's private WebView storage on phones, browser
  storage on the web); devices do not sync with each other.
- **Backup & Restore** (in the menu) exports the vault as an encrypted `.vkbackup` file, locked with
  a passphrase you choose. On the phone, **Save to phone** stores it via the system save dialog and
  **Share** sends it to Drive, email, WhatsApp, etc. **Restore** picks a backup file, asks for its
  passphrase and replaces the vault on this device. The passphrase cannot be recovered.
- Data is stored unencrypted on the device, as in the web app. A master password with encryption
  can be added later.
- Uninstalling the app (or clearing its storage) deletes the vault on that phone — keep a recent
  backup file somewhere off the phone.
- When updating a test build over USB, use `adb install -r` (keeps data); `flutter install`
  uninstalls first and wipes the vault.
