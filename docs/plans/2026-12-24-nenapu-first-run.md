# Nenapu First-Run Setup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An owner sets up a server and manages its accounts from Nenapu itself, never from PocketBase's dashboard.

**Architecture:** A Go package `server/internal/accounts` holds the account rules, setup, admin routes and commands, registered from `app.Register` like the others. The app gets a `lib/src/setup/` and a `lib/src/accounts/` folder and uses `nenapu_ui` widgets.

**Tech stack:** as today; no new dependency.

**Spec:** [2026-12-24-nenapu-first-run-design.md](2026-12-24-nenapu-first-run-design.md)

## Global constraints

- One issue, one branch and one pull request per task. Tests first.
- Admin routes check the mark on the account in the database, not in the token.
- Errors to the app are JSON with a short `code`; the app owns the wording.
- Codes and passwords are never written to the log.
- Passwords: at least 8 characters. Setup code: 8 characters from `ABCDEFGHJKMNPQRSTUVWXYZ23456789`, shown as `XXXX-XXXX`, accepted with or without the dash and in any case.

## Review focus

1. Two people send the setup form at the same moment: one wins, the other is told it is already set up. (Task 2)
2. The last admin tries to turn off, remove or demote themselves, directly through the API. (Task 3)
3. Removing an account with thousands of photos is cut off half way: running it again finishes the job. (Task 3)
4. A phone is backing up when its account is turned off or its password reset: the queue pauses and nothing is lost. (Task 4)
5. The app is closed on the "choose your password" screen: it is still required on return. (Task 4)

## Tasks

### 1. Accounts on the server
Files: `migrations/008_accounts.go`, `internal/accounts/{accounts,commands}.go`, `internal/assets/hooks.go`, `main.go`.
- [x] `users`: yes/no fields `admin`, `disabled`, `must_change_password`. Update rule: `id = @request.auth.id` and none of the three in the body (`:isset = false`). Delete rule: none. Auth rule: `disabled = false`.
- [x] `assets`: number field `bytes`, original plus preview, set when the asset is created and filled in for existing ones from disk. A missing file counts as 0 and does not stop the migration.
- [x] Migration: accounts exist and none is admin → the oldest becomes one.
- [x] `SetTemporaryPassword(app core.App, user *core.Record) (string, error)`: makes the password, sets `must_change_password`, ends all sessions. Changing one's own password clears the field.
- [x] Commands `reset-password EMAIL` and `make-admin EMAIL`; an unknown email is a clear error and a non-zero exit.
- [x] Tests: a member cannot set any of the three fields or delete themselves, and can change name and password; a disabled account cannot sign in and its old token gets 401; migration on an empty, an old and an already migrated database.

### 2. Setup on the server
Files: `internal/accounts/{setup,start,dashboard}.go`.
- [x] `GET /api/nenapu/setup` → `{"needed": bool, "name": string}`, open to all.
- [x] `POST /api/nenapu/setup` with `code`, `server_name`, `name`, `email`, `password` → the same answer as signing in. 403 `wrong_code`, 409 `already_set_up`, 429 `too_many_tries`. The check and the account are one transaction. The server name is PocketBase's application name setting.
- [x] Terminal text as in the design, for: all addresses, this machine only, https with a domain, already set up. PocketBase's installer is switched off.
- [x] `serve --dashboard`; without it `/_` and `/_/…` are 404 and superuser sign-in is 403.
- [x] Tests: each answer above; the code in lower case and without the dash; two at once; the code is gone after use; no code in the log.

### 3. Admin routes
Files: `internal/accounts/admin.go`.
- [x] Under `/api/nenapu/admin`, admins only (403 otherwise): `GET users` (id, name, email, admin, disabled, created, photos, bytes), `POST users` (name, email → account and temporary password), `PATCH users/{id}` (name, admin, disabled), `POST users/{id}/reset-password`, `DELETE users/{id}` (email), `PATCH server` (name).
- [x] Refusals: 409 `own_account` for turning off, demoting or removing oneself; 409 `not_turned_off`; 400 `email_does_not_match`; 409 `email_in_use`.
- [x] Removing: photos in batches, then spaces and the account together, so an account is whole until the end.
- [x] Tests: a member and a guest get nothing from any route; every refusal; after removal no records or files are left and another account's are untouched; removal resumed after stopping half way; no route returns a photo.

### 4. Setup and passwords in the app
Files: `lib/src/setup/{setup_screen,setup_status}.dart`, `lib/src/auth/{auth_controller,sign_in_screen,new_password_screen}.dart`, `lib/src/router.dart`.
- [x] `Future<SetupStatus> setupStatus(NenapuClient)`; anything but the expected JSON means "not needed".
- [x] `/setup` reads `code` from the address. The gallery opens there when the server needs it. Sign-in links to it and moves to it.
- [x] A `must_change_password` session opens only the new-password screen, also after a restart; afterwards the person stays signed in with the new password.
- [x] Tests: each server answer has its own message; the form keeps what was typed after an error; an older server; the review focus lines 4 and 5.

### 5. Accounts in the app
Files: `lib/src/accounts/{server_account,accounts_repository,accounts_screen,form_dialog}.dart`, `lib/src/settings/settings_screen.dart`.
- [x] The list, Add, and the actions in the design. The temporary password is shown once, with Copy.
- [x] "Accounts" is shown to admins only. Name and password for everyone.
- [x] Tests: a member sees no Accounts; each action and each refusal; Remove stays off until the email matches; text at 200%.

### 6. Finish
- [ ] README: the new way to set up; the dashboard under maintenance.
- [ ] `design.md` and `status.md`.
- [ ] A new server set up in Chrome from the printed link, a second person added and removed, with the real binary. An existing data folder updated the same way.
- [ ] On Santosh's phone: set up with the code, and add a second account.
