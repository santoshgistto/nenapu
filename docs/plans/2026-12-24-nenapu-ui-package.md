# Nenapu UI Package Implementation Plan

**Goal:** One package holds the app's look and the widgets its screens repeat, and today's screens use it.

**Architecture:** `app/packages/nenapu_ui`, a Flutter package that depends on Flutter and `material_ui` only. It is given text, callbacks and picture widgets, and never sees an asset, an account or the server.

**Spec:** [2026-12-24-nenapu-ui-design.md](2026-12-24-nenapu-ui-design.md), sections 4 and 10 (step 2). Issue #112.

## Global constraints

- Colours and corner sizes exactly as in the spec's section 4. Every text pair at least 4.5 to 1.
- DM Sans is bundled, with its licence. Nothing is fetched from the internet.
- No change to layout, navigation or wording in this step.
- Only widgets that a screen uses now. The frame, the Days/Months/Years switch, the new album card, the settings row and the heart on tiles are added by the steps that need them.

## Review focus

1. Text at 200% size in a message or card: scrolls or wraps, never overflows.
2. A photo's tile in dark mode, or on a pale photo: the length and the tick stay readable.
3. A failed or slow picture inside a tile: the tile still responds and keeps its shape.
4. A screen reader on a tile: says photo or video, its length, and whether it is chosen.
5. Dismissing a dialog by tapping outside: counts as No.

## Tasks

### 1. Theme and font
Files: `lib/src/colors.dart`, `lib/src/theme.dart`, `fonts/`, `LICENSE`; `test/theme_test.dart`.
- [x] `ThemeData nenapuTheme(Brightness brightness)`; `abstract final class NenapuCorners { panel, card, tile }`.
- [x] Tests: each colour in the spec's table, contrast of every pair, corner sizes, font family, all four weights bundled.

### 2. Shared widgets
Files: one per widget in `lib/src/`; tests beside them.
- [x] `Message({IconData? icon, required String title, String? body, Widget? action, Widget? secondary})` and `MessagePage({required Message message})`, which centres it and scrolls.
- [x] `PhotoTile({required Widget picture, String? videoLength, bool? chosen, String? note, VoidCallback? onTap, VoidCallback? onLongPress})`. `chosen` null means not choosing; `note` dims the picture and covers it with a label.
- [x] `SectionHeading(String label)`, `StatusCard({bool problem, required List<Widget> children})`, `StatusLine({required IconData icon, required String text})`.
- [x] `Future<bool> askToConfirm(BuildContext, {String? title, required String message, required String confirm})` and `void showNotice(BuildContext, String text)`.
- [x] Tests: the review focus list above, in light and dark.

### 3. Use it in the app
- [x] `app.dart` uses `nenapuTheme`. The four message widgets, five yes/no dialogs, tiles, picker tiles and the Backup cards are replaced.
- [x] The app's tests pass unchanged, except where they name a replaced widget.
- [x] The App workflow formats, analyses and tests the package.
- [x] The web gallery is checked in Chrome, light and dark, with outside network blocked.
