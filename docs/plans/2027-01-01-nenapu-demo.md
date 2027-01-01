# Nenapu Public Demo (steps 1 and 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A server started with `--demo EMAIL` lets anybody look at that account's library from the web gallery, with one tap and no password, and refuses every change a visitor tries.

**Architecture:** One mark on an account (`demo_visitor`) and one rule in the gate: a visitor's request is either on a short list and goes on as the owner's, or stops with 403. A small `demo` package makes the visitor's account and hands out sessions. The web gallery asks the version route whether its server is a demo and then offers "Look around". Nothing is registered, answered or shown on a server started without `--demo`.

**Tech Stack:** Go 1.27, PocketBase v0.43.3 (`ganigeorgiev.com/pocketbase/pocketbase`), Flutter 3.50.4 with Riverpod and go_router, Python 3 for the end-to-end script.

**Spec:** `docs/plans/2027-01-01-nenapu-demo-design.md`. This plan covers steps 1 and 2 of its section 8. Steps 3 to 5 (hiding what a visitor cannot use, the phone app, Credits) get their own plan. So does `nenapu report` saying that a server is a demo: the command does not know how the server was started.

## Global Constraints

- Work on issue #288: one branch and one pull request per task group (server: Tasks 1 to 4; app: Tasks 5 and 6; docs: Task 7), squash-merged.
- A server started without `--demo` behaves exactly as today: no new route, no new field in any answer.
- The server decides what a visitor may do, from a list. What is not on the list is refused.
- Refusal text, exactly: `This is a demo. Nothing can be changed.`
- Line on Photos, exactly: `Demo: a sample library. Nothing is saved.`
- A visitor never gets: the owner's email or account record, the list of accounts, the trash, hidden people.
- A visitor's session lasts 24 hours and cannot be renewed.
- At most 30 visitor sessions a minute are given out, for the whole server.
- No code for older versions (no backward compatibility before the stable release). `Fit` stays 1: an app that does not know demos shows its normal sign-in.
- PocketBase names below were checked against the code in this repository, not against v0.43.3's documentation for calls this repository does not make yet (`NewStaticAuthToken`, `FindAuthRecordByEmail`). Read `go doc` for those before Task 1 and use the v0.43.3 equivalent if a name differs.
- Comments and messages in the voice of the existing code: plain words, what and why.
- Do not build the Android APK. App tests run in the **App** workflow on the pull request.

## Review Focus

1. **A visitor's session on a server that is no demo any more** (restarted without `--demo`): every request is refused with 401, never answered as a member with an empty library. (Test in Task 2.)
2. **The owner is missing**: `--demo` names no account, or the account was turned off or removed while the server runs. "Look around" answers 503 with `The demo is not ready.`, a visitor's requests get the same, nothing panics. (Tests in Tasks 2 and 3.)
3. **Asking for what is hidden**: `hidden=1` on people, the count of hidden memories, the trash, "Same person?" questions. All refused. (Test in Task 2.)
4. **Files**: a visitor's file link opens the owner's photo and gives 404 for another account's photo. (Test in Task 4.)
5. **How the email is typed**: `--demo " Me@Example.com "` finds the account `me@example.com`. (Test in Task 2.)

---

## File structure

```
server/
  migrations/015_demo_visitor.go       # the mark, and who may sign in with a password
  internal/gate/visitor.go             # what a visitor may ask; whose library is shown
  internal/gate/visitor_test.go
  internal/gate/gate.go                # Options.Demo; the rule in the hook
  internal/demo/demo.go                # the visitor's account, SessionPath
  internal/demo/demo_test.go
  internal/version/version.go          # "demo" in the answer
  internal/accounts/admin.go           # visitors are no accounts to manage
  internal/accounts/start.go           # what the terminal says
  internal/app/app.go                  # --demo, demo.Register
  internal/app/visitor_routes_test.go  # every route has a verdict
scripts/e2e_demo.py                    # a real binary, from outside
app/lib/src/
  api/nenapu_client.dart               # ServerVersion.demo, demoSession(), DemoRefused
  auth/auth_controller.dart            # lookAround(), SignedIn.visitor
  auth/demo_entry_screen.dart          # "Look around"
  auth/sign_in_screen.dart             # pageServerIsDemoProvider
  library/demo_line.dart               # the line on Photos
```

---

### Task 1: The mark and the visitor's account

**Files:**
- Create: `server/migrations/015_demo_visitor.go`, `server/internal/demo/demo.go`, `server/internal/demo/demo_test.go`
- Modify: `server/internal/gate/gate.go` (Options), `server/internal/accounts/admin.go`, `server/internal/app/app.go`, `server/internal/testutil/testutil.go`

**Interfaces:**
- Produces: `gate.FieldVisitor = "demo_visitor"`; `gate.Options.Demo string` (the owner's email; empty means no demo); `demo.Register(app core.App, opts *gate.Options)`; `demo.VisitorEmail = "visitor@demo.invalid"`; `demo.Visitor(app core.App) (*core.Record, error)`; test helper `testutil.NewDemoApp(t testing.TB, ownerEmail string) *tests.TestApp` (an app registered with `Gate.Demo = ownerEmail`).

- [ ] **Step 1: Write the failing tests** in `demo_test.go`

```go
func TestVisitorIsMadeOnADemoServerOnly(t *testing.T) {
	plain := testutil.NewTestApp(t)
	defer plain.Cleanup()
	testutil.Serve(t, plain)
	if _, err := demo.Visitor(plain); err == nil {
		t.Fatal("a server that is no demo has a visitor")
	}

	app := testutil.NewDemoApp(t, "owner@example.com")
	defer app.Cleanup()
	testutil.Serve(t, app)
	testutil.Serve(t, app) // a second start makes no second one
	v, err := demo.Visitor(app)
	if err != nil || !v.GetBool(gate.FieldVisitor) || v.GetBool(accounts.FieldAdmin) {
		t.Fatalf("visitor: %v %v", v, err)
	}
	if n, _ := app.CountRecords("users"); n != 1 {
		t.Fatalf("%d accounts", n)
	}
}

func TestVisitorCannotSignInOrBeMade(t *testing.T) {
	// 1. auth-with-password as demo.VisitorEmail with any password: 400.
	// 2. A member PATCHes their own record with {"demo_visitor": true}: 404 (the update rule), and the field stays false.
	// 3. An admin's GET /api/nenapu/admin/users does not list the visitor.
	// 4. An admin's PATCH, reset-password and DELETE on the visitor's id: 404.
}
```

Write items 1 to 4 out with `testutil.Serve(...).Call(...)`, one assertion each.

- [ ] **Step 2: Run** `cd server && go test ./internal/demo/ -count=1`. Expected: FAIL (package does not compile).

- [ ] **Step 3: Migration `015_demo_visitor.go`.** Add `&core.BoolField{Name: gate.FieldVisitor}` to `users`; append ` && @request.body.demo_visitor:isset = false` to `UpdateRule`; set `AuthRule` to `disabled = false && demo_visitor = false`. The way back removes the field and restores both rules as 008 left them.

- [ ] **Step 4: `demo.Register`.** On serve, when `opts.Demo != ""`: make the account `demo.VisitorEmail` if there is none, with name `Visitor`, the mark set, verified, and a random password of 40 characters that is kept nowhere. `demo.Visitor` finds it by email and returns an error when there is none.

- [ ] **Step 5: `accounts/admin.go`.** `listAccounts` leaves out records with the mark; `change` and the other routes that take `{id}` answer 404 for one.

- [ ] **Step 6: Wire it.** `app.go`: `serve.Flags().StringVar(&opts.Gate.Demo, "demo", "", "show the library of the account with this email to everybody, who can change nothing")` and `demo.Register(app, &opts.Gate)` in `Register`. Add `testutil.NewDemoApp`.

- [ ] **Step 7: Run** `cd server && go test ./... -count=1`. Expected: PASS.

- [ ] **Step 8: Commit** `Demo: the visitor's account and its mark (#288)`.

### Task 2: The rule for visitors

**Files:**
- Create: `server/internal/gate/visitor.go`, `server/internal/gate/visitor_test.go`
- Modify: `server/internal/gate/gate.go`

**Interfaces:**
- Consumes: `gate.FieldVisitor`, `gate.Options.Demo`, `testutil.NewDemoApp`, `demo.Visitor`.
- Produces: `gate.Refusal = "This is a demo. Nothing can be changed."`; `gate.NotReady = "The demo is not ready."`; `gate.DemoOwner(app core.App, opts *Options) (*core.Record, error)` (the account `--demo` names, trimmed and lower-cased; an error when there is none or it is turned off); `gate.VisitorMay(method, path string, query url.Values) bool`.

- [ ] **Step 1: Write the failing tests** in `visitor_test.go` (package `gate_test`)

```go
func TestVisitorMay(t *testing.T) {
	yes := []struct{ method, path, query string }{
		{"GET", "/api/health", ""},
		{"GET", "/api/nenapu/version", ""},
		{"GET", "/api/collections/assets/records", "page=2"},
		{"GET", "/api/collections/assets/records/abc", ""},
		{"GET", "/api/collections/albums/records", ""},
		{"GET", "/api/collections/album_assets/records", ""},
		{"GET", "/api/collections/spaces/records", ""},
		{"GET", "/api/collections/space_members/records", ""},
		{"GET", "/api/collections/space_assets/records", ""},
		{"POST", "/api/files/token", ""},
		{"GET", "/api/files/assets/abc/photo.jpg", "token=x"},
		{"GET", "/api/nenapu/timeline/months", ""},
		{"POST", "/api/nenapu/search", ""},
		{"GET", "/api/nenapu/memories", ""},
		{"GET", "/api/nenapu/people", ""},
		{"GET", "/api/nenapu/people/abc", ""},
		{"GET", "/api/nenapu/people/abc/assets", ""},
		{"GET", "/api/nenapu/assets/abc/faces", ""},
	}
	no := []struct{ method, path, query string }{
		{"GET", "/api/collections/users/records", ""},
		{"GET", "/api/collections/users/records/abc", ""},
		{"POST", "/api/collections/users/auth-refresh", ""},
		{"PATCH", "/api/collections/users/records/abc", ""},
		{"POST", "/api/collections/assets/records", ""},
		{"PATCH", "/api/collections/assets/records/abc", ""},
		{"DELETE", "/api/collections/albums/records/abc", ""},
		{"GET", "/api/collections/embeddings/records", ""},
		{"GET", "/api/collections/faces/records", ""},
		{"GET", "/api/nenapu/people", "hidden=1"},
		{"GET", "/api/nenapu/people/questions", ""},
		{"GET", "/api/nenapu/memories/hidden", ""},
		{"POST", "/api/nenapu/memories/hidden", ""},
		{"GET", "/api/nenapu/trash", ""},
		{"POST", "/api/nenapu/trash", ""},
		{"GET", "/api/nenapu/assets/exists", "sha256=x"},
		{"POST", "/api/nenapu/assets/abc/original", ""},
		{"POST", "/api/nenapu/faces", ""},
		{"GET", "/api/nenapu/admin/users", ""},
		{"GET", "/api/nenapu/setup", ""},
		{"GET", "/api/nenapu/something-new", ""},
	}
	// each yes: VisitorMay is true; each no: false
}

func TestVisitorReadsTheOwnersLibraryAndChangesNothing(t *testing.T) {
	// owner uploads one photo; other@example.com uploads another.
	// As the visitor: GET assets lists exactly the owner's photo.
	// As the visitor: PATCH that photo {"favorite": true} -> 403, message gate.Refusal, and the photo is unchanged.
	// As the visitor: GET /api/collections/users/records/<owner id> -> 403.
}

func TestVisitorWithoutADemo(t *testing.T) {
	// A visitor record on a server with Demo == "": GET assets -> 401.
	// Demo names nobody: GET assets -> 503, message gate.NotReady.
	// Demo names an account that is turned off: 503.
	// Demo is " Owner@Example.com " and the account is owner@example.com: 200.
}
```

- [ ] **Step 2: Run** `cd server && go test ./internal/gate/ -run Visitor -count=1`. Expected: FAIL (`VisitorMay` undefined).

- [ ] **Step 3: `visitor.go`.** `VisitorMay` is a list of method and pattern, as the `yes` table says, and false for everything else; `hidden` in the query of a people path makes it false. `DemoOwner` as in Interfaces.

- [ ] **Step 4: The hook in `gate.go`**, after the check for superusers and before `must_change_password`: for a request whose `e.Auth` has the mark: no `opts.Demo` → `e.UnauthorizedError`; `DemoOwner` fails → 503 with `NotReady`; `!VisitorMay(...)` → `e.ForbiddenError(Refusal, nil)`; otherwise `e.Auth = owner` and on. The rules of the collections and Nenapu's routes then answer as for the owner. If PocketBase has already remembered who asks before the gate runs (its request info is cached), clear or replace that too: the second test fails otherwise.

- [ ] **Step 5: Run** `cd server && go test ./... -count=1`. Expected: PASS.

- [ ] **Step 6: Commit** `Demo: a visitor reads the owner's library and changes nothing (#288)`.

### Task 3: "Look around", and saying that this is a demo

**Files:**
- Modify: `server/internal/demo/demo.go`, `server/internal/demo/demo_test.go`, `server/internal/version/version.go`, `server/internal/version/version_test.go`, `server/internal/accounts/start.go`, `server/internal/accounts/accounts.go`, `server/internal/app/app.go`

**Interfaces:**
- Consumes: `gate.DemoOwner`, `demo.Visitor`, `gate.NotReady`.
- Produces: `demo.SessionPath = "/api/nenapu/demo/session"`. `POST` without a body answers 200 with `{"token": string, "record": {"id", "collectionId", "collectionName", "name": "Visitor", "demo_visitor": true}}`. `version.Register(app core.App, demo func() bool)`; the version answer has `"demo": true` on a demo server and no such key otherwise. `accounts.Start` gains `Demo string` and `DemoReady bool`.

- [ ] **Step 1: Write the failing tests**

```go
func TestLookAround(t *testing.T) {
	// Demo app with the owner present.
	// POST SessionPath as nobody -> 200; record.name == "Visitor"; record has no "email".
	// The token, sent as Authorization, lists the owner's photos (GET assets -> 200).
	// The token's claims expire between 23 and 25 hours from now.
	// POST /api/collections/users/auth-refresh with it -> 403.
}

func TestLookAroundIsNotAlwaysThere(t *testing.T) {
	// A server that is no demo: POST SessionPath -> 404.
	// Demo names nobody: 503, gate.NotReady.
	// The 31st POST within one minute (clock from Options.Now) -> 429; a minute later -> 200.
}

func TestVersionSaysDemo(t *testing.T) { // in version_test.go
	// demo app: body has "demo": true, for nobody and for a member.
	// plain app: the body has no key "demo".
}

func TestStartSaysDemo(t *testing.T) { // next to the existing tests of Start
	// Start{URL: "http://0.0.0.0:8090", Demo: "a@b.c", DemoReady: true}.String() contains
	//   "This is a demo: everybody may look at the library of a@b.c."
	// DemoReady false: contains
	//   "It becomes a demo once there is an account for a@b.c."
	// Demo "": contains neither.
}
```

- [ ] **Step 2: Run** `cd server && go test ./internal/demo/ ./internal/version/ ./internal/accounts/ -count=1`. Expected: FAIL.

- [ ] **Step 3: The route**, registered in `demo.Register` only when `opts.Demo != ""`. The token is a static one for 24 hours (`record.NewStaticAuthToken`), so that it cannot be renewed. The count of the last minute is kept in memory, with `opts.Now`.

- [ ] **Step 4: `version.Register(app, demo func() bool)`**; `app.go` passes `func() bool { return opts.Gate.Demo != "" }`. `omitempty` keeps the key away otherwise.

- [ ] **Step 5: `Start`.** The two lines of the test, after the address. `accounts.Register` fills `Demo` from `opts.Gate.Demo` and `DemoReady` from `gate.DemoOwner`.

- [ ] **Step 6: Run** `cd server && go test ./... -count=1 && go vet ./...`. Expected: PASS.

- [ ] **Step 7: Commit** `Demo: "Look around", and the server says that it is a demo (#288)`.

### Task 4: Every route, and a real binary

**Files:**
- Create: `server/internal/app/visitor_routes_test.go`, `scripts/e2e_demo.py`
- Modify: `.github/workflows/release.yml` (run the script next to `e2e_gate.py`)

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: `TestEveryRouteHasAVerdictForVisitors`.** It reads the non-test `.go` files under `server/internal`, collects every registration of the form `.GET(`, `.POST(`, `.PUT(`, `.PATCH(`, `.DELETE(` with the file it is in, and compares that set with a table in the test: file, method, first argument as written, and `allowed` or `refused`. A registration that is not in the table, or a line of the table that matches nothing, fails with `decide whether a visitor may ask this, in gate/visitor.go and here`. For each line, the test also asks `gate.VisitorMay` with a made-up path of that route and expects the table's verdict.

- [ ] **Step 2: Run** `cd server && go test ./internal/app/ -run EveryRoute -count=1`. Expected: PASS with the table complete; add a throwaway `.GET("/x", nil)` to a file to see it FAIL, then take it out.

- [ ] **Step 3: `scripts/e2e_demo.py BINARY`**, in the style of `scripts/e2e_gate.py`: starts the binary with `--demo owner@example.com` on a free port and an empty data folder, sets it up with the code from its output, and checks from outside:
  1. the version answer has `"demo": true`;
  2. `POST /api/nenapu/demo/session` gives a token;
  3. the owner uploads a photo, and the visitor's list shows it;
  4. the visitor gets a file link and the photo's bytes are the uploaded ones;
  5. a second account uploads a photo, and the visitor's file link gives 404 for it;
  6. the visitor's upload, `PATCH` of the photo and `DELETE` of it each give 403 with the refusal text;
  7. the same binary started without `--demo` on the same data: the session route gives 404, the version answer has no `demo`, and the old visitor token gets 401.

- [ ] **Step 4: Run** `scripts/build.sh linux/amd64 && python3 scripts/e2e_demo.py dist/nenapu-linux-amd64` (with `SKIP_WEB=1` where Flutter is missing). Expected: `7 checks passed`.

- [ ] **Step 5: Commit** `Demo: every route has a verdict for visitors, and a check from outside (#288)`. Open the pull request for Tasks 1 to 4.

### Task 5: The gallery offers "Look around"

**Files:**
- Create: `app/lib/src/auth/demo_entry_screen.dart`, `app/test/auth/demo_entry_test.dart`
- Modify: `app/lib/src/api/nenapu_client.dart`, `app/lib/src/auth/auth_controller.dart`, `app/lib/src/auth/sign_in_screen.dart`, `app/lib/src/router.dart`, `app/test/fake_server.dart`

**Interfaces:**
- Consumes: the server's `"demo": true` and `POST /api/nenapu/demo/session`.
- Produces: `ServerVersion.demo` (bool, false without the key); `NenapuClient.demoSession()` → `Future<RecordAuth>`; `AuthController.lookAround(String serverUrl)` → `Future<void>`, throwing `ServerCheckFailure` or `DemoNotReady`; `SignedIn.visitor` (bool); `visitorProvider` (`Provider<bool>`); `pageServerIsDemoProvider` (`FutureProvider.autoDispose<bool>`, false in the phone app and when the server does not answer); `DemoEntryScreen`.

- [ ] **Step 1: Write the failing tests** in `demo_entry_test.dart`, with the fake server answering `{"fit": 1, "demo": true}` and a session:

```dart
testWidgets('a demo server opens on Look around', (tester) async {
  // pump the app as the web gallery of a demo server
  expect(find.text('Nenapu demo'), findsOneWidget);
  expect(find.text('A sample library to look around in. Nothing can be changed.'), findsOneWidget);
  expect(find.widgetWithText(FilledButton, 'Look around'), findsOneWidget);
  expect(find.text('Sign in'), findsOneWidget);
});

testWidgets('Look around signs in as a visitor', (tester) async {
  // tap Look around
  // authControllerProvider is SignedIn with visitor == true; the timeline is shown
});

testWidgets('Sign in leads to the usual form', (tester) async {
  // tap Sign in: 'Sign in to Nenapu' and the password field are shown
});

testWidgets('a server that is no demo shows the usual form', (tester) async {
  // version answers {"fit": 1}: no 'Look around' anywhere
});

test('a restored session remembers that it is a visitor', () {
  // encodeSession of a record with demo_visitor true, then restore: SignedIn.visitor is true
});

test('a visitor\'s session is not renewed', () {
  // renewSession for such a session returns true without asking the server
});
```

- [ ] **Step 2: Run** `cd app && flutter test test/auth/demo_entry_test.dart`. Expected: FAIL.

- [ ] **Step 3: Client.** `ServerVersion.demo`; `demoSession()` posts to the route and returns `RecordAuth.fromJson`, throwing `DemoNotReady` for 503 and 429.

- [ ] **Step 4: Controller.** `lookAround` connects as `signIn` does, asks for the session, puts it into the client's auth store and opens it. `SignedIn.visitor` comes from the record's `demo_visitor`, also in `restore`. `renewSession` leaves a visitor's session alone.

- [ ] **Step 5: Screens.** `DemoEntryScreen` with Napi's Welcome pose, the two texts, a filled "Look around" and a text button "Sign in" that opens `SignInScreen`. The router shows it in place of `SignInScreen` while `pageServerIsDemoProvider` is true and nobody asked for the form. A failure of "Look around" shows `The demo is not ready. Try again in a minute.` under the button.

- [ ] **Step 6: Run** `cd app && flutter analyze && flutter test`. Expected: no issues, PASS.

- [ ] **Step 7: Commit** `Demo: the gallery offers "Look around" (#288)`.

### Task 6: The line on Photos, and saying no kindly

**Files:**
- Create: `app/lib/src/library/demo_line.dart`, `app/test/library/demo_line_test.dart`
- Modify: `app/lib/src/library/timeline_screen.dart`, `app/lib/src/api/nenapu_client.dart`, `app/lib/src/home_shell.dart`

**Interfaces:**
- Consumes: `visitorProvider`.
- Produces: `demoLine = 'Demo: a sample library. Nothing is saved.'`; `demoRefusal = 'This is a demo. Nothing can be changed.'`; `DemoRefused` (an exception thrown by `NenapuClient.guard` for a 403 whose message is `demoRefusal`); `demoRefusedProvider` (a counter that goes up with each).

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('a visitor sees the line above the photos', (tester) async {
  // signed in as a visitor: find.text(demoLine) is there, above the first day
});

testWidgets('a member does not', (tester) async {
  // signed in as a member: find.text(demoLine) finds nothing
});

testWidgets('a change that the server refuses says why, once', (tester) async {
  // as a visitor, the fake server answers a favourite with 403 and the refusal text
  // tap the heart: find.text(demoRefusal) is shown; the heart is as it was
  // no other notice ("Couldn't ...") is shown with it
});
```

- [ ] **Step 2: Run** `cd app && flutter test test/library/demo_line_test.dart`. Expected: FAIL.

- [ ] **Step 3: `DemoLine`**, a sliver-free widget that `timeline_screen.dart` puts first in its scroll view when `visitorProvider` is true. It uses the notice colours of `nenapu_ui` and stays when scrolled back to the top.

- [ ] **Step 4: `guard`** throws `DemoRefused` and raises `demoRefusedProvider`; `home_shell.dart` listens and calls `showNotice(context, demoRefusal)`. Where a screen catches a failed change and shows its own notice, `DemoRefused` passes without one.

- [ ] **Step 5: Run** `cd app && flutter analyze && flutter test`. Expected: PASS.

- [ ] **Step 6: Commit** `Demo: the line on Photos, and what a refused change says (#288)`. Open the pull request for Tasks 5 and 6.

### Task 7: Say how, and turn it on

**Files:**
- Modify: `docs/install.md`, `SECURITY.md`, `docs/status.md`, `README.md`

- [ ] **Step 1: `docs/install.md`**, under "On Railway, or another host that runs containers": a demo is started with `--demo EMAIL`; on Railway that is the service's start command, `nenapu serve --http 0.0.0.0:$PORT --dir /data --demo EMAIL`. What visitors can and cannot do, in three lines.
- [ ] **Step 2: `SECURITY.md`**: the visitor's account, the list in `gate/visitor.go`, that a visitor's file link opens every photo of the shown account, and that the shown account should hold nothing private.
- [ ] **Step 3: `docs/status.md`**: what of the demo is built, and what is left (steps 3 to 5 of the design).
- [ ] **Step 4: Commit** `Demo: how to run one (#288)` and open the pull request.
- [ ] **Step 5: With Santosh, not alone:** once the sample photos are on the Railway server, set the start command there, redeploy, and go through "Look around" in a browser. The README gets its link to the demo only after that.
