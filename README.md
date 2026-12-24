<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo/nenapu-logo-dark.svg">
    <img src="docs/logo/nenapu-logo.svg" alt="Nenapu" width="360">
  </picture>
</h1>

> [!WARNING]
> Nenapu is under development. Features are missing and things may change or break between versions. Do not keep your only copy of any photo or video in it. See [what works today](docs/status.md).

Nenapu (ನೆನಪು, "memory") is a self-hosted photo and video library. The server is a single program with one database and one data folder, built to run on a Raspberry Pi or a small home PC.

This repository contains the server (accounts, a private space per account, photo and video upload with duplicate rejection, albums) and the Flutter app for Android, iOS and the web. The web gallery is built into the server binary, so there is nothing else to host.

## Download

Binaries are built on request, to keep GitHub Actions usage low. To get them without installing Go:

1. Open the repository's **Actions** tab and choose the **Server** workflow.
2. Click **Run workflow** on `main` and wait for the green tick.
3. Open that run and, under **Artifacts**, download `nenapu-binaries` and unzip it.

The Android app works the same way: run the **App** workflow by hand and download `nenapu-android`.

Tagged versions are also published under **Releases**, where each binary downloads directly.

| File | Machine |
|---|---|
| `nenapu-linux-arm64` | Raspberry Pi 4/5 (64-bit OS) |
| `nenapu-linux-amd64` | Intel/AMD mini PC running Linux |
| `nenapu-darwin-arm64` | Apple Silicon Mac |

After downloading, make the file runnable. On a Mac, also clear the download quarantine, because the binary is not signed by Apple:

```sh
chmod +x nenapu-darwin-arm64
xattr -d com.apple.quarantine nenapu-darwin-arm64   # macOS only
```

## Run

With the binary for your machine (renamed to `nenapu` here):

```sh
./nenapu serve --http 0.0.0.0:8090
```

Open `http://<machine>:8090/` in a browser for the web gallery and `http://<machine>:8090/_/` for the admin dashboard. The gallery is served by the binary itself and needs no internet connection.

Create the first admin account:

```sh
./nenapu superuser upsert you@example.com 'a-long-password'
```

## Search by description

In the phone app, open Settings (the round button at the top) and turn on **Search index**. The phone then looks at each photo with a small AI model and stores a list of numbers for it on your server. After that, the search bar at the top finds photos from a description, such as "beach sunset". Descriptions in other languages work to varying degrees.

- The models run on the phone. The server only compares numbers, so it stays one small program with nothing extra to install.
- The models are downloaded from Hugging Face on first use, not bundled with the app: 186 MB for indexing, and a further 288 MB the first time you search. Both downloads follow the "Use Wi-Fi only" setting.
- Indexing runs while the app is open.
- The web gallery has no search yet.

## Accounts

Public sign-up is closed: nobody can register themselves. An admin creates each account from the admin dashboard at `/_/` (collection `users`, "New record"). Every new account gets its own private "Personal" space automatically.

## Data and backup

Everything Nenapu stores lives in the `pb_data/` folder next to the binary: the database and every uploaded file. To back up, stop the server and copy that folder. To restore, put it back.

Use an SSD or hard drive for `pb_data/`, not a Raspberry Pi's SD card.

## Build from source

Requires Go 1.27 or newer, and Flutter 3.50 or newer for the web gallery.

```sh
scripts/build.sh                # all targets into dist/
scripts/build.sh linux/arm64    # Raspberry Pi only
SKIP_WEB=1 scripts/build.sh     # without the web gallery
```

The script builds the web gallery first and compiles it into the binaries. Without Flutter installed, or with `SKIP_WEB=1`, the binaries are still built and serve a placeholder page at `/` instead.

Targets: `linux/arm64` (Raspberry Pi), `linux/amd64` (mini PC), `darwin/arm64` (Apple Silicon Mac). The binaries are static and need nothing else installed.

Run the tests:

```sh
cd server && go test ./...
```

## Layout

```
server/      Go server (PocketBase embedded as a library)
scripts/     build scripts; scripts/ai holds checks for the AI models
app/         Flutter app for Android, iOS and web (macOS later)
app/packages/nenapu_ai/   on-device AI: turns pictures and text into vectors
app/packages/nenapu_media/   gallery access, previews, video playback and the photo editor
docs/        design.md (what Nenapu is and why) and status.md (what works today)
docs/plans/  the step-by-step build plans, finished and upcoming
docs/logo/   the logo, for light and dark backgrounds
```

## Built on

[PocketBase](https://pocketbase.io) v0.43.3, MIT licensed.

## License

Copyright (C) 2026 Santosh

Nenapu is free software under the [GNU Affero General Public License v3.0](LICENSE) (`AGPL-3.0-only`). You may use, change and share it. If you distribute it, or let people use a changed version over a network, you must offer them the source code under the same license.

Third-party code and files keep their own licenses.
