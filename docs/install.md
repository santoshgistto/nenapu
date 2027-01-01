# Install Nenapu

From the download to a first backup, in about half an hour. Commands are typed in a terminal on the machine that will hold the photos.

| You need | |
|---|---|
| A machine that stays on | Raspberry Pi 4 or 5 with a 64-bit system, an Intel or AMD PC with Linux, or a Mac with Apple Silicon |
| Room | About as much as the photos take on the phones, and the same again on another disk for the copy. An SSD or hard drive, not a Raspberry Pi's SD card |
| A phone | Android 10 or newer. There is no iPhone app yet; iPhones can look at photos in the browser |

## 1. The server

### On a Raspberry Pi or a Linux PC

Take `nenapu-linux-arm64` for a Raspberry Pi and `nenapu-linux-amd64` for a PC. In the folder you downloaded it to:

```sh
sudo useradd --system --home /srv/nenapu --shell /usr/sbin/nologin nenapu
sudo install -D -m 755 nenapu-linux-arm64 /opt/nenapu/nenapu
sudo install -d -o nenapu -g nenapu -m 700 /srv/nenapu
```

`/srv/nenapu` will hold all photos. If they should be on another disk, mount that disk there first.

Now have it start with the machine. Download [nenapu.service](../deploy/nenapu.service) and:

```sh
sudo install -m 644 nenapu.service /etc/systemd/system/nenapu.service
sudo systemctl daemon-reload
sudo systemctl enable --now nenapu
journalctl -u nenapu -n 20 --no-pager
```

The last command shows a link such as `http://192.168.1.20:8090/#/setup?code=K7M4-QX2P`.

### On a Mac

```sh
mkdir -p ~/nenapu
mv ~/Downloads/nenapu-darwin-arm64 ~/nenapu/nenapu
chmod +x ~/nenapu/nenapu
xattr -d com.apple.quarantine ~/nenapu/nenapu    # it is not signed by Apple
```

Download [nenapu.plist](../deploy/nenapu.plist), then:

```sh
sed "s/NAME/$(whoami)/" ~/Downloads/nenapu.plist > ~/Library/LaunchAgents/nenapu.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/nenapu.plist
sleep 3; cat ~/nenapu/nenapu.log
```

The last command shows the link. macOS may ask whether Nenapu may accept connections: allow it. The Mac must not sleep, or phones cannot reach it: System Settings > Energy.

### On Railway, or another host that runs containers

Nenapu is made for a machine at home. To try it on a host such as [Railway](https://railway.com) instead, the repository has a [Dockerfile](../Dockerfile) that builds the server with the web gallery inside.

On Railway: create a service from a fork of this repository, add a **volume at `/data`**, set the health check to `/api/health`, and give the service a public address. Without the volume every update deletes all photos.

The link to set it up is in the service's logs. It names an address inside Railway: use your service's public address with the same ending, such as `https://nenapu.up.railway.app/#/setup?code=K7M4-QX2P`.

- Nenapu keeps 500 MB of the disk free, so the volume has to be a good deal larger than that. A volume of Railway's trial plan is not.
- Railway gives an upload 5 minutes. A long video on a slow connection does not make it.
- The photos are on somebody else's machine, and the server can read them.

## 2. Your account

Open the link in a browser at home. Give the server a name and create your account; you are its admin. The code in the link changes with each start and works only until this is done.

Add others under **Settings > Accounts**. Each gets their own private photos.

If the browser cannot open the link from another device, a firewall on the machine blocks port 8090. With `ufw`: `sudo ufw allow from 192.168.0.0/16 to any port 8090 proto tcp`.

## 3. The phone

1. Download `nenapu-android.apk` on the phone and open it. Android asks whether the browser may install apps: allow it.
2. Enter the address from the link, such as `192.168.1.20:8090`, and sign in.
3. Open **Backup** (the cloud at the top), turn it on, and allow access to **all** photos and to their location. Without the location, Android removes the place from every photo it hands out.
4. Allow notifications. They are used for one thing: to tell you when nothing was backed up for three days.
5. Leave the phone charging on Wi-Fi with the app open for the first backup. Many gigabytes of videos can take a night.

After that it goes on by itself. Some phones stop apps that are not open. On Samsung: Settings > Battery > Background usage limits > Never sleeping apps > add Nenapu. On Xiaomi: the app's settings > Autostart. The Backup page says when the last backup was.

## 4. Copy it to another disk

A photo that was deleted from the phone is then only on the server. So copy the server, best every night, to another disk. It works while the server runs:

```sh
sudo -u nenapu /opt/nenapu/nenapu backup /media/usb/nenapu --dir /srv/nenapu
```

The user `nenapu` has to be allowed to write there: `sudo install -d -o nenapu -m 700 /media/usb/nenapu`. On a Mac: `~/nenapu/nenapu backup /Volumes/USB/nenapu`.

- The first time it copies everything, after that only what is new, and it compares each file after writing it. `--check-all` also reads everything that was copied before.
- It never deletes from the copy, so what somebody deletes by mistake is still there. The databases of the last 14 copies are in `earlier/`.
- It ends with an error if something is missing or damaged on the server itself.

For every night at 3:15, run `sudo crontab -u nenapu -e` and add this line:

```
15 3 * * * /opt/nenapu/nenapu backup /media/usb/nenapu --dir /srv/nenapu
```

**To restore,** stop the server and copy the folder back. Copy it; do not start the server on the copy itself.

```sh
sudo systemctl stop nenapu
sudo mv /srv/nenapu /srv/nenapu-damaged
sudo cp -a /media/usb/nenapu /srv/nenapu
sudo systemctl start nenapu
```

Try this once before you need it.

## 5. Away from home

**Do not open port 8090 on your router.** Nenapu does not encrypt: passwords and photos would travel readable for everybody in between.

**Recommended: [Tailscale](https://tailscale.com).** A private network between your own devices, free for a family. Install it on the server's machine and on the phone, sign in on both, then on the server's machine:

```sh
sudo tailscale serve --bg 8090
```

The first time it may show a link to turn on HTTPS for your network. Then it shows an address such as `https://raspberrypi.tail1234.ts.net`. Sign in to the app with that address: it works at home and away, and nobody else can reach it.

**With a domain of your own:** put a proxy with HTTPS in front, such as [Caddy](https://caddyserver.com), whose whole configuration is:

```
photos.example.com {
    reverse_proxy 127.0.0.1:8090
}
```

Start Nenapu with `--http 127.0.0.1:8090` then, so that it can be reached only through the proxy. Everybody on the internet can now try to sign in: use long passwords. If the proxy runs on another machine, add `--trusted-proxy` with its address. A proxy such as Cloudflare's, which limits how large an upload may be, refuses long videos.

To change the address in the app, sign out and in again. Nothing is backed up twice.

## 6. Update

Update the server and the phones together until the first stable version; they say so when they do not fit.

```sh
sudo -u nenapu /opt/nenapu/nenapu backup /media/usb/nenapu --dir /srv/nenapu
sudo systemctl stop nenapu
sudo install -m 755 nenapu-linux-arm64 /opt/nenapu/nenapu
sudo systemctl start nenapu
```

On the phone, install the new APK **over** the old one. Do not uninstall it: Android would delete the app's list of what is backed up, and it has to look at everything again.

An older server does not start on the data of a newer one. The way back is the copy.

## 7. Leave

Your photos are ordinary files, exactly as the phone made them, in `storage/` in the data folder: one folder for each photo, with the original and a file called `preview`. Dates and places are in the files; albums and names of people are only in the database.

## When something does not work

- `journalctl -u nenapu -n 100` shows what the server said, and `/opt/nenapu/nenapu report --dir /srv/nenapu` how it is doing.
- In the app: **Settings > Report a problem**.
- Nobody can sign in as admin? `sudo -u nenapu /opt/nenapu/nenapu reset-password you@example.com --dir /srv/nenapu`
