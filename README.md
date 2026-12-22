# Nenapu

Nenapu (ನೆನಪು, "memory") is a self-hosted photo and video library. The server is a single program with one database and one data folder, built to run on a Raspberry Pi or a small home PC.

This repository currently contains the server foundation: accounts, a private space per account, photo and video upload with duplicate rejection, and albums. The mobile, web and desktop apps come next.

## Run

Download or build the binary for your machine, then:

```sh
./nenapu serve --http 0.0.0.0:8090
```

Open `http://<machine>:8090/` for the web page and `http://<machine>:8090/_/` for the admin dashboard.

Create the first admin account:

```sh
./nenapu superuser upsert you@example.com 'a-long-password'
```

## Accounts

Public sign-up is closed: nobody can register themselves. An admin creates each account from the admin dashboard at `/_/` (collection `users`, "New record"). Every new account gets its own private "Personal" space automatically.

## Data and backup

Everything Nenapu stores lives in the `pb_data/` folder next to the binary: the database and every uploaded file. To back up, stop the server and copy that folder. To restore, put it back.

Use an SSD or hard drive for `pb_data/`, not a Raspberry Pi's SD card.

## Build from source

Requires Go 1.27 or newer.

```sh
scripts/build.sh                # all targets into dist/
scripts/build.sh linux/arm64    # Raspberry Pi only
```

Targets: `linux/arm64` (Raspberry Pi), `linux/amd64` (mini PC), `darwin/arm64` (Apple Silicon Mac). The binaries are static and need nothing else installed.

Run the tests:

```sh
cd server && go test ./...
```

## Layout

```
server/      Go server (PocketBase embedded as a library)
scripts/     build scripts
app/         Flutter app for Android, iOS, web and macOS (not yet added)
```

## Built on

[PocketBase](https://pocketbase.io) v0.43.3, MIT licensed.
