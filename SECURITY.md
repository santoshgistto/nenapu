# Security

## Reporting a hole

Please do not open a public issue. Use **Security > Report a vulnerability** on this repository's GitHub page, or write to the owner of the repository. Say what you did, what happened, and which version it was (`nenapu --version`).

Nenapu is in beta and kept by one person. Holes that show photos to somebody else, or lose them, come before everything else. Only the latest version gets fixes.

## What the server does

- Everybody has their own photos. Each request is checked against the account it comes from; photo files need a link that works for a few minutes.
- Admins see names, emails and how much room somebody uses. They do not see photos in Nenapu. They can however give an account a new password, and whoever runs the machine can read the files on its disk.
- Ten wrong passwords in a minute, or fifty in an hour, and that address has to wait.
- Somebody who has not signed in can send very little and has half a minute for it.
- PocketBase's dashboard, its superusers and its routes for maintenance are closed unless the server is started with `--dashboard`.
- A new password, or an admin turning the account off, ends all its sessions at once.

`scripts/e2e_gate.py` tries these from outside against a real server.

## What it does not do

- **It does not encrypt.** At home the app talks to it over plain HTTP. For use from elsewhere, put it in a private network such as Tailscale, or behind HTTPS.
- **The app does not check that it talks to your own server.** On another Wi-Fi, a machine with the same address as yours at home could pretend to be it and be sent new photos. With HTTPS or Tailscale it cannot.
- It does not limit how much one account may store. The people with accounts are people you know.
- The files on its disk are not encrypted. If the machine could be stolen, encrypt the disk.
- Signing out forgets the session on the device. To end it everywhere, change the password.
