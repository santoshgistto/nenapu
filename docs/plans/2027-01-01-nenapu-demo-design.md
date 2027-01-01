# Nenapu: public demo

Date: 2027-01-01 · Status: approved by Santosh, 2027-01-01 · Issue #288 · Builds on [design.md](../design.md)

## 1. What and why

Somebody who finds Nenapu on GitHub cannot see what it does without setting up a server. A public demo lets them look first, in the web gallery and in the phone app.

The demo is a Nenapu server like any other, on Railway (#282), started with one more option. It holds a sample library of photos that may be shown to everybody (#284).

**Goals**
- A visitor gets in with one tap and no password, on the web and in the phone app.
- A visitor sees a real library: timeline, albums, favourites, people, memories, and search by description in the phone app.
- A visitor can change nothing, whatever app or tool they use.
- Santosh has an account of his own on the demo server. With it the server behaves as always: he backs up, indexes and arranges the sample library from his phone, and visitors see the result at once.
- A server that is not started as a demo behaves exactly as today.

**Not included**
- Sharing between accounts in general. Only the demo visitor looks into another account's library.
- Sample photos that come with the server, or a reset. Nothing a visitor does needs undoing.
- Search in the web gallery. It does not run there today either.
- Making Railway tell the server each visitor's address (see Risks).

**Would make it a failure**
- A visitor changes, adds or deletes anything.
- A visitor sees Santosh's email, the list of accounts, the trash, or people he has hidden.
- A visitor's session can be turned into Santosh's, or lets somebody sign in with a password.
- Any new way in on a server that is not a demo.
- The Nenapu app talks to the demo server without the person having asked for the demo.

## 2. Approaches

| How the visitor sees the sample library | Trade-off | Decision |
|---|---|---|
| 1. The visitor's account looks into the owner's library. The server answers what it asks from the owner's library and refuses every change | One copy. What the owner adds shows at once. One rule in one place on the server | **Chosen by Santosh** |
| 2. Share the owner's library with the visitor's account | The right feature in the long run, but search, people and memories only know an account's own photos. Most of sharing would have to be built first | Rejected |
| 3. Copy the owner's library into the visitor's account | Viewing needs no change, but everything is stored twice and has to be copied again after each update | Rejected |

| Who prepares the library | Trade-off | Decision |
|---|---|---|
| Two accounts: Santosh's own, and the public visitor | The phone indexes the samples as it does any library, and the public account never has to be trusted | **Chosen by Santosh** |
| One account, with the server made read-only between updates | Nothing to build for a second account, but updating means restarting the server open | Rejected |

| How a visitor gets in | Trade-off | Decision |
|---|---|---|
| A button, no password | No shared password to leak or change, nothing to type | **Chosen** (proposed by Claude) |
| A shared email and password, shown on the page | Nothing new on the sign-in screen, but the password can be guessed at, handed round, and has to be kept from changing | Rejected |

## 3. What is shown

**Sign-in, on a demo server** (web gallery and phone app)

```
  [Napi, Welcome]
  Nenapu demo
  A sample library to look around in. Nothing can be changed.

  [ Look around ]

  Sign in                      (small; for the person who keeps the demo)
```

**Sign-in in the phone app, before a server is chosen**

```
  Server address   [ 192.168.1.20:8090      ]
  [ Continue ]
  Set up a new server
  Try the demo                 (fills in the demo's address and opens the screen above)
```

**Inside, as a visitor.** Everything looks as it does for a member, with these differences:

- A line at the top of Photos: "Demo: a sample library. Nothing is saved." It stays.
- The account button shows "Visitor". Settings holds About, Licences, Credits and "Leave the demo".
- **Credits** lists each sample photo's author, licence and source. It is a page of the server, filled from the credits file of #284, which is kept in the repository.
- Not shown at all: the backup button and Backup, "Search index" and "Group people", Accounts, Your account, Trash, Report a problem.
- Not offered: edit, delete, favourite, add to or remove from an album, new album, naming, joining or hiding people, "Same person?", changing a cover, removing wrong photos, sending a memory away.
- Shown as the owner left them: favourites, albums, people and their names, memories.

**Search in the phone app.** The phone needs its model before it can understand a description. A member gets it by turning on "Search index", which a visitor does not have. So the first tap on the search bar asks: "To search, the phone downloads a model once (size). [Download] [Not now]". Nothing about the visitor's own photos is read or sent.

**As Santosh.** He signs in with his email and password and has the whole app, as on any server.

## 4. How it behaves

- **Turning it on.** `nenapu serve --demo EMAIL`, where EMAIL is the account whose library is shown. If there is no such account yet (a new server), the server starts, says so in the terminal, and is a demo once the account exists. Setting up stays as it is: with the code from the terminal.
- **The visitor's account** is made by the server. It has no password that works, is no admin, owns nothing, and is not in the list of accounts. There is one; every visitor uses it.
- **Getting in.** "Look around" asks the server for a visitor's session. No more than a fixed number are given out per minute for the whole server.
- **A visitor's session** lasts a day and is not renewed. After that the app is back at "Look around".
- **Reading.** What a visitor asks to see is answered as if the owner had asked, but for the owner's account details, the accounts, the trash and hidden people, which a visitor does not get.
- **Changing.** Every request of a visitor that would change something is refused with "This is a demo. Nothing can be changed." The server decides this, not the app: a list of what a visitor may ask, and everything else is refused. The list is reading, searching, and asking for the link to a file.
- **The phone app as a visitor** does not back up, does not index, does not look for faces, and does not start background work. A phone that was signed in to another server before keeps that server's list of what is backed up untouched.
- **The apps learn that a server is a demo** from the question they already ask before sign-in (whether their versions fit). A server that is no demo does not mention it.
- **Other accounts** on the demo server, if Santosh adds any, are ordinary and private. Only the one named with `--demo` is shown.
- **An older app** that does not know about demos shows its normal sign-in. Nobody gets in by mistake; a visitor needs the new app.

## 5. Server

- One start option, and one mark on an account ("demo visitor") beside the admin mark. A visitor can never be an admin, and the mark cannot be set through any request.
- The rule lives in the gate, where every request already passes once it is known who asks: for a visitor, allowed requests go on as the owner's, the rest stop there. Nothing else in the server learns about demos, so a route added later is closed to visitors until it is put on the list.
- One new route gives out a visitor's session, and exists only on a demo server.
- The answer about versions gains one field on a demo server.
- The credits file is in the repository and is built into the server, so a change to it reaches Railway with the next push. The page exists only on a demo server. An empty file gives a page that says there are no credits yet.
- `nenapu report` says whether the server runs as a demo.

## 6. Risks

- **The list of what a visitor may ask.** One path too many is a way to change or to see something. The build needs a test that tries every route of the server as a visitor, and fails when a new route has no answer on the list.
- **Files.** A photo is fetched with a short-lived link. A visitor's link must open the owner's photos and nothing else, and not the files of other accounts.
- **Everybody has one address.** On Railway the server sees Railway's address for every visitor (#282). Wrong passwords from anybody count against everybody, so Santosh's own sign-in can be held up for a while by a stranger. Visitors type no password, so they are not affected. This needs its own change (believing Railway about who asks) and is not part of this design.
- **Cost and room.** The demo needs Railway's paid plan: the trial credit ends, and its volume is too small to take uploads (Nenapu keeps 500 MB free). Samples at 1920 pixels keep the library well under 1 GB.
- **People in the samples.** The demo is open to everybody and shows grouped faces. Only photos of people who agreed go in (#286).
- **Search model download.** A visitor on mobile data downloads a large file. The question says how large before it starts.

## 7. Decisions for Santosh

Approved as proposed, with the design.

| Question | Decision | Why |
|---|---|---|
| Is the demo's address built into the app? | Yes, set when the app is built; a build without it has no "Try the demo" | One tap for visitors. The app contacts it only after that tap. People who build Nenapu themselves get no link to your server unless they set one |
| Memories on the demo | Leave as they are: "this day in earlier years" | With about 150 photos over four years, roughly one day in three has a card. A wider window only on the demo would show something the product does not do |
| Names under People | Visitors see the names you give | You choose them knowing they are public. First names or made-up ones |

## 8. Build order, behind the switch

Santosh asked for the demo to be built behind a feature flag. The two switches of this design are that flag: the server's `--demo` option, and the app acting on a demo only when its server says it is one. Nothing shows on a server started without `--demo`, so each step is merged to main when it is done.

1. Server: the rule for visitors, "Look around", and the test that tries every route as a visitor.
2. Web gallery: the demo sign-in and the line "Nothing is saved". A change a visitor tries is answered with "This is a demo. Nothing can be changed."
3. Hiding what a visitor cannot use.
4. Phone app: "Try the demo", and the question before the search model is downloaded.
5. Credits.

The server on Railway is started with `--demo` after step 2, once the sample photos are in. Steps 3 to 5 improve it while it is public.

## 9. Calls made by Claude, to check while reading

- "Look around" has no password (section 2).
- A visitor's session lasts one day.
- The visitor does not see Trash at all, rather than seeing it read-only.
- Credits is a page of the server, built from a file in the repository, not a list in the app: Railway offers no simple way to put a file into the server's data folder, and a push already redeploys it.
- The search model is offered on the first tap on search, not downloaded by itself.
- `--demo` names the owner by email, rather than taking the first admin.
- Report a problem is hidden for visitors: it describes the phone and the server, and there is nobody for them to send it to.

## 10. Left to the builder

- Names of the route, the field in the versions answer, and the mark on the account.
- How many visitor sessions a minute.
- How the app keeps "I am a visitor" for a session, and where the screens ask it.
- The words of the terminal's lines, in the voice of the existing ones.
- Tests: every route as a visitor; a visitor's file link against another account's file; a server without `--demo` has no new route and no new field; the apps' visitor screens.
- Update `docs/install.md` (running a demo), `SECURITY.md` (what a visitor can and cannot do), `docs/status.md`.
