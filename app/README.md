# Nenapu app

The Flutter app for Android, iOS, web and macOS. One codebase; the web build is embedded in the server binary.

Requires Flutter 3.50 or newer (Dart 3.14).

```sh
flutter pub get
flutter analyze
flutter test
flutter run            # on a connected phone, emulator or simulator
```

Identifier: `com.santosh.nenapu`. Minimum Android 10 (API 29), iOS 15.

## Install on an Android phone without building

Every change to the app builds an APK. On the repository's **Actions** tab, open the **App** workflow, pick the newest green run, and download `nenapu-android` under Artifacts. Unzip it, copy `app-release.apk` to the phone and open it; Android will ask you to allow installing from that source.

This APK is signed with a test key. It is for trying the app, not for publishing.
