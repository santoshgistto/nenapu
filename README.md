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

The terminal shows a link. Open it in a browser, give your server a name and create your account. You are the admin.

```
Nenapu is running. Set it up here:
http://192.168.1.20:8090/#/setup?code=K7M4-QX2P

Setting up from the phone app? The code is K7M4-QX2P
```

The code is made afresh at every start and works only until the server is set up. The gallery is served by the binary itself and needs no internet connection.

Without `--http 0.0.0.0:8090` only the machine itself can reach the server.

**Updating a server you already use:** make a copy first (see [Data and backup](#data-and-backup)), then replace the binary and start it. Until the first stable version, update the server and the apps together: they say so when they do not fit. An older server does not start on the data of a newer one, so the way back is the copy.

## Search by description

In the phone app, open Settings (the round button at the top) and turn on **Search index**. The phone then looks at each photo with a small AI model and stores a list of numbers for it on your server. After that, the search bar at the top finds photos from a description, such as "beach sunset". Descriptions in other languages work to varying degrees.

- The models run on the phone. The server only compares numbers, so it stays one small program with nothing extra to install.
- The models are downloaded from Hugging Face on first use, not bundled with the app: 186 MB for indexing, and a further 288 MB the first time you search. Both downloads follow the "Use Wi-Fi only" setting.
- Indexing runs while the app is open.
- The web gallery has no search yet.

## People

Turn on **Group people** in the phone app's Settings. The phone then looks for faces in each photo while the app is open, and the server groups the ones that look alike. Once somebody is in three photos they appear under **People**, in the app and the web gallery, where you can give them a name.

- It is off until you turn it on. The phone downloads two small models once (39 MB).
- What it learns about faces is stored on your own server and nowhere else. Turning it off offers to delete all of it.
- Nenapu would rather ask "Same person?" than guess, so one person, a child above all, can start as several groups.
- `uv run scripts/ai/try_faces.py FOLDER` shows on your own computer how a folder of photos would be grouped. On the phone, Settings > Test report does the same with its own photos.

## Trash

A deleted photo goes to **Settings > Trash** for 30 days and can be brought back as it was, with its albums, people and favorite. After that it is deleted for good.

- Copies on your phone are never touched.
- The next backup does not bring a photo back that is in the trash.
- Deleting does not free space on the server straight away. **Empty trash** does.

## Accounts

Nobody can register themselves. An admin adds people in **Settings > Accounts**, in the app or the web gallery, and gives each a temporary password. Nenapu asks them to choose their own when they sign in. Everyone's photos are private: admins see names, emails and storage, never photos. Whoever runs the machine can still read the files on its disk.

An account can be turned off, which signs the person out everywhere and keeps their photos, and then removed, which deletes them for good.

When no admin can sign in, run these on the server's machine. The server can keep running.

```sh
./nenapu reset-password you@example.com
./nenapu make-admin you@example.com
```

### Who can reach the server

Nenapu speaks plain HTTP. That is fine inside your home. **Do not open its port on your router:** passwords and photos would travel readable for everybody in between. See [SECURITY.md](SECURITY.md) for what the server does against strangers, and for what it does not.

If a proxy such as Caddy runs on another machine than Nenapu, start the server with `--trusted-proxy ADDRESS`. Otherwise it takes everybody for one visitor, and one person's wrong passwords keep the others out for a while.

### PocketBase's dashboard

Nenapu is built on PocketBase, whose own dashboard you should not need. It is closed: `/_/` is not found and PocketBase's superusers cannot sign in. For maintenance, start the server with `--dashboard`, and create a superuser with `./nenapu superuser upsert EMAIL PASSWORD`. A superuser can read and change everything.

## Data and backup

Everything Nenapu stores lives in the `pb_data/` folder next to the binary: the database and every uploaded file. Use an SSD or hard drive for it, not a Raspberry Pi's SD card.

**Copy it to another disk, every night if you can.** A phone that backs up to Nenapu is one copy, and Nenapu is the second; a photo deleted from the phone is then only here. This works while the server runs:

```sh
./nenapu backup /media/usb/nenapu
```

- The first time it copies everything, after that only what is new, and compares each file after writing it. `--check-all` also reads everything that was copied before.
- It never deletes from the copy, so what somebody deletes by mistake is still there. The databases of the last 14 copies are kept in `earlier/`.
- It ends with an error when something is missing or damaged on the server itself.

For every night at 3:15 on Linux, run `crontab -e` and add a line with the full paths. The folder with `pb_data` has to be named, because cron starts somewhere else:

```
15 3 * * * /home/pi/nenapu/nenapu backup /media/usb/nenapu --dir /home/pi/nenapu/pb_data
```

**To restore,** stop the server, move the damaged `pb_data` away, and copy the folder to its place. Copy it, do not start the server on the copy itself:

```sh
cp -a /media/usb/nenapu pb_data
```

The server leaves 500 MB of the disk free. Before that is reached, phones say that the server is full and wait; nothing already stored is lost.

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
