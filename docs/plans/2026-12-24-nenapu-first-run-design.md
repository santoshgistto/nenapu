# Nenapu: first-run setup and accounts

Date: 2026-12-24 · Status: **waiting for Santosh's review**; nothing is built until then · Issue #105 · Builds on [design.md](../design.md)

## 1. What and why

Setting up a server today means using PocketBase's own setup page and database screens. Someone who opens the gallery first sees only "Sign in", with no way forward. The owner should set up Nenapu, and manage the people who use it, without ever seeing PocketBase.

**Goals**
- From starting the server to being signed in: one link, one form.
- An admin adds, helps and removes people from inside Nenapu, on web and phone.
- Nobody but the owner can claim a new server.

**Not included:** open sign-up, invitation links, storage limits, email, and sharing between accounts.

**Would make it a failure**
- Any step that needs `/_/`.
- A person making themselves an admin.
- A server left with no admin who can sign in and no way back.

## 2. Approaches

| Who can claim a new server | Trade-off | Decision |
|---|---|---|
| First person to open it, as Immich does | Nothing to type, but anyone who gets there first becomes admin | Rejected |
| A setup code shown in the server's terminal | Proves the person runs the server. Typed only when setting up from the phone | **Chosen by Santosh** |

| What a Nenapu admin is | Trade-off | Decision |
|---|---|---|
| A mark on an ordinary account | One kind of account and one sign-in. What an admin may do is a short list the server checks | **Chosen** |
| A PocketBase superuser | Nothing to build, but it can read and change everything in the database, through a second sign-in | Rejected |

## 3. First run

The terminal shows, in place of PocketBase's messages:

```
Nenapu is running. Set it up here:
http://192.168.1.20:8090/#/setup?code=K7M4-QX2P

Setting up from the phone app? The code is K7M4-QX2P
```

- The address is the machine's own on the home network when the server listens on all addresses. When it listens only on the machine itself, a line says that phones cannot reach it and gives the command that lets them.
- The code has 8 characters without look-alikes (no 0, O, 1, I, L), is made afresh at every start, is kept in memory only, and stops working when setup is done. After 10 wrong codes in a minute, the server refuses more for a minute.
- The code sits after the `#`, so browsers do not send it to servers or proxies as part of the address.
- Once set up, the terminal shows only where Nenapu is running.

**Setup screen**

```
Set up Nenapu
Setup code       K7M4-QX2P        (filled in by the link)
Server name      Home photos
Your name        Santosh
Email            you@example.com
Password         ••••••••
[ Create account ]
```

In the phone app there is also the server address. "Set up a new server" on the sign-in screen opens it, and so does signing in to a server that is not set up. In the gallery, a server that is not set up opens on this screen. Afterwards the person is signed in.

## 4. Accounts

For admins only, under "Server" on the Backup tab. It moves to Settings when that screen exists.

```
Accounts                              [ Add ]
Santosh       Admin              84.2 GB
Priya                            12.6 GB
Ravi          Turned off          0.4 GB
```

- **Add:** name and email. The server makes a temporary password, shown once with a copy button.
- **Reset password:** the same, for someone who forgot theirs. It signs them out everywhere.
- **Temporary password:** at the next sign-in the person must choose their own before anything else opens.
- **Turn off:** signs them out everywhere and refuses sign-in. Their photos stay. It can be turned on again.
- **Remove:** only for an account that is turned off. The admin types its email. Its photos, albums and files are deleted for good; the screen says so and gives the number and size.
- **Make admin, or stop being one.** Nobody can turn off, remove or demote themselves, so there is always an admin.
- **Server name** can be changed.
- **Storage** counts originals and previews, not the small thumbnails the server makes.

Everyone, admin or not, can change their own name and password on the same screen as "Server".

**Privacy.** Admin screens show names, emails, counts and sizes, never photos. Whoever runs the machine can still read the files on disk, and the screen for adding someone says so.

## 5. PocketBase's dashboard

- `/_/` answers "not found", and superusers cannot sign in, unless the server is started with `--dashboard`.
- PocketBase's own setup link is never shown and no browser window opens.
- `./nenapu superuser` still works for maintenance.

## 6. Commands on the server

- `./nenapu reset-password you@example.com` prints a temporary password.
- `./nenapu make-admin you@example.com`

Both work while the server is running. Being able to run them is the proof of ownership.

## 7. Existing servers

On the first start after updating, if there are accounts but no admin, the oldest account becomes one, and the terminal says which. `make-admin` changes it. No setup screen appears. Everything else is as before.

An updated app on an older server shows neither setup nor Accounts. An older server answers unknown addresses with the gallery's page, so the app checks what comes back, not only that something did.

## 8. What was tried first

Three risky points were tested on a copy of the server (PocketBase v0.43.3):

| Point | Found | So |
|---|---|---|
| Editing one's own account | A signed-in person could set any new field on it, including an admin mark | The account rule refuses the fields only an admin may change. Tested: admin mark refused, name and password still work |
| Removing an account with albums | Refused, because albums and their photos point back to the person | Its spaces go first, then its photos, then the account. Tested: nothing left behind, on disk either |
| Hiding the dashboard | It is built into PocketBase | A check in front of it answers "not found". Tested |

People can also delete their own account through the API today. That is closed: only an admin removes accounts.

## 9. Calls made by Claude, to check while reading

- Remove needs "turned off" first; there is no waiting period. Immich waits 7 days.
- The admin sees a temporary password instead of choosing one.
- The oldest account becomes admin on an existing server.
- No limit on the number of admins.
- Passwords are at least 8 characters.
