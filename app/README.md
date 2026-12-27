# Nenapu app

The Flutter app for Android, iOS, web and macOS. One codebase; the web build is embedded in the server binary.

Requires Flutter 3.50 or newer (Dart 3.14).

```sh
flutter pub get
flutter analyze
flutter test
flutter run            # on a connected phone, emulator or simulator
```

Identifier: `com.santosh.nenapu`. Minimum Android 10 (API 29), iOS 16. The app has not been run on an iPhone yet.

## Install on an Android phone without building

On the repository's **Actions** tab, open the **App** workflow, start it with **Run workflow**, wait until it is green, and download `nenapu-android` under Artifacts. Unzip it, copy `app-release.apk` to the phone and open it; Android will ask you to allow installing from that source.

### The signing key

Android installs an APK over the app only when both are signed with the same key. Make one once, on your own computer (`keytool` comes with Java and with Android Studio), and store it as two secrets of the repository:

```sh
keytool -genkeypair -keystore nenapu.jks -alias nenapu -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Nenapu"
base64 < nenapu.jks | gh secret set ANDROID_KEYSTORE --repo santoshgistto/nenapu
gh secret set ANDROID_KEYSTORE_PASSWORD --repo santoshgistto/nenapu
```

The last command asks for the password chosen in the first. Keep `nenapu.jks` and the password in a safe place, and never commit them: without them no update can be installed over the app. The workflow does not build an APK without the secrets.
