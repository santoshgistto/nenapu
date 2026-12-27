# Working on Nenapu

- **Talk first.** Open an issue that says what is missing or wrong before you write code. The plan and what is wanted are in the milestones.
- **One change, one pull request**, from a branch named after the issue. It is merged when the checks pass.
- **Tests come with the change.** For a bug, first the test that shows it.
- **Nenapu does not call home.** No analytics, no fonts or scripts from elsewhere, nothing fetched that the person has not turned on.
- **Never put real photos of people into the repository**, nor names, addresses or keys. Tests use made-up or public-domain pictures; say where they are from.
- Until the first stable version there is no compatibility between versions. When an app and a server of before and after no longer work together, raise `Fit` in `server/internal/version/version.go` and `fit` in `app/lib/src/version/version.dart`. Photos themselves are always carried over.

Server: `cd server && go vet ./... && go test ./...`. App: `cd app && flutter analyze && flutter test`. Against a real server: `scripts/e2e_*.py`, each says how.

By contributing you agree that your work is published under the project's licence, AGPL-3.0-only.

## Publishing a version

1. Write `docs/releases/vX.Y.Z.md`, or `vX.Y.Z-beta.N.md`.
2. `git tag vX.Y.Z && git push origin vX.Y.Z`. The Release workflow tests, builds, tries the server with a library of the version before, and publishes. A tag with a dash becomes a pre-release.
