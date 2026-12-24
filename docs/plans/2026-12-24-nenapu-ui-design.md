# Nenapu: new look and UI package

Date: 2026-12-24 · Status: **waiting for Santosh's approval** · Builds on [design.md](../design.md)

## 1. What and why

The app works, but it looks like standard Material with Nenapu's colours. Santosh made a prototype (`nenapu-ui`) of how it should look on desktop and phone. This document turns that prototype into something that can be built on today's app and server, and adds the screens the prototype does not have.

**Goals**
- The app and the web gallery look like the prototype, in light and dark.
- One package, `nenapu_ui`, holds the look and the shared widgets.
- Wide windows get a proper layout.
- Photos can be marked as favorites, and old photos can be reached quickly.

**Not included**
- People, Highlights, slideshow, web upload and web search. Each arrives with its own plan and takes a place already reserved here (section 7).
- Tags, and a separate Flashbacks page.
- Restyling the photo editor.

**Would make it a failure**
- A menu item or button for something that does not work yet.
- Slower scrolling than today.
- Any font, icon or image fetched from the internet: the web gallery must work without it.

## 2. Approaches

| Where UI code lives | Trade-off | Decision |
|---|---|---|
| Package with the theme and shared widgets; screens stay in the app | One place for the look. The package needs no server or account, so it is easy to test | **Chosen by Santosh** |
| Package with the screens too | Would pull accounts, server access and backup into the package | Rejected |
| A folder inside the app | Least work, but nothing stops UI code from depending on the rest | Rejected |

| Tags and Flashbacks | Decision |
|---|---|
| Tags | Left out (Santosh). Search by description covers most uses without typing tags |
| Flashbacks | Part of Highlights (Santosh) |

| Shape of photos in the grid | Trade-off | Decision |
|---|---|---|
| Square tiles, as in the prototype | Tidy under day headings; uses the thumbnails the server already makes | **Proposed** |
| Staggered, photos keep their shape (issue #104) | Shows whole photos, but each day ends in a ragged edge, and most days have few photos | Not proposed for the timeline |

**To confirm:** the prototype and issue #104 disagree. This design follows the prototype. If approved, #104 is closed, or kept for album pages only.

## 3. Mockups

Phone. "Viewer" looks the same in light and dark.

![Phone screens](ui/phone.jpg)

Web gallery.

![Web gallery](ui/wide.jpg)

Mockups show the finished state of this plan. The pictures come from the prototype.

## 4. The package

`app/packages/nenapu_ui`, next to `nenapu_ai` and `nenapu_media`. It depends on Flutter and `material_ui` only. It never sees an asset, an account or the server: it is given text, callbacks and image widgets.

It contains:
- **Theme:** `nenapuTheme(Brightness)`, colours, spacing and corner sizes.
- **Font:** DM Sans (SIL Open Font License), bundled. Text in Kannada and other scripts DM Sans lacks uses the system font.
- **Frame:** side bar, narrow side bar, bottom bar, header with search bar, rounded panel.
- **Widgets:** photo tile (video length, heart, tick), section heading, Days/Months/Years switch, album card, message with picture or icon, status card, settings row, confirm dialog.

The message widget replaces four near-identical ones in Photos, Albums, Search and Backup.

**Colours**

| Use | Light | Dark |
|---|---|---|
| Background | `#F1F7F5` | `#0C1715` |
| Panel | `#FFFFFF` | `#13211E` |
| Text | `#182E2B` | `#E2EEEA` |
| Quiet text | `#566863` | `#9DB3AD` |
| Fields and cards | `#E4EEEA` | `#1F302C` |
| Selected item, and its text | `#C8EEE4`, `#004E45` | `#1F4B43`, `#B4F0E1` |
| Main button, and its text | `#006C60`, `#FFFFFF` | `#7FD8C4`, `#00382F` |
| Waiting count, and its text | `#FF5900`, `#001D1C` | same |

Every text pair above has a contrast of at least 4.5 to 1. Light or dark follows the device.

**Corners:** panel 26 (phone 22), cards 18, tiles 7 (phone 5), buttons fully round.

## 5. Layout

| Window width | Navigation | Columns (normal / small tiles) |
|---|---|---|
| Up to 700 | Bottom bar | 3 / 4 |
| 701 to 1100 | Narrow side bar, icon above label | 5 / 7 |
| Over 1100 | Side bar | 6 / 8, more as the window grows so tiles stay under about 190 wide |

Width decides, not orientation. Today every landscape window gets five columns, which makes photos very large on a desktop.

Navigation has Photos, Albums and Favorites. The Backup tab goes away: its status becomes the cloud icon in the header, with the waiting count, and opens the Backup screen. The round button with the account's initial opens Settings.

On phones the logo row scrolls away and the search bar stays.

## 6. Screens

**Photos.** Day headings show "Today" with the date beside it. The grid button switches between normal and small tiles, and the choice is remembered.
- *Days:* as today.
- *Months:* the same grid with one heading per month.
- *Years:* one card per year with a cover and a count. Tapping one opens Months at that year, with a "Back to newest" button.

**Selecting.** A long press starts it on phones; on wide windows a tick appears when the pointer is over a tile. Actions: Add to album, Favorite. There is no bulk delete until Trash exists (issue #107), because deleting is permanent today.

**Albums.** Large cover cards with the name and number of photos on the picture. "New album" sits beside the title. Rename and Delete move into the album page's menu. Albums without a cover show an icon. The app does not know the number of photos today; it can count an album's entries through the existing API, so this needs no server change.

**Favorites.** The same grid. When empty: "No favorites yet", "Tap the heart on a photo to keep it here."

**Viewer.** Date and time at the top; Favorite, Edit, Details and Delete at the bottom. A tap hides or shows both. Edit is offered on phones and for photos only, as today. Wide windows also get previous and next buttons and the arrow keys. Swiping follows the list the photo was opened from; today it always follows the timeline.

**Search.** Tapping the search bar opens the search screen, which behaves as it does today. The bar is not shown where search cannot run, which includes the web gallery. The filter button in the prototype waits until there is something to filter by.

**Backup.** A status card, a separate card for items that failed with their reasons and Retry, then the three switches. Every state the app has today keeps its wording: off, no permission, selected photos only, waiting for Wi-Fi, trying again soon, signed out, up to date.

**Settings (new).** Account email and server, Backup, Search index switch, Licences, Sign out. In the web gallery, Backup says that it runs from the phone app, and Search index is not shown. Search's "Turn on the search index in Backup" becomes "in Settings".

**Sign-in and empty library.** Three tilted prints from the prototype's pictures, bundled at a small size.

**Accessibility.** Every icon button has a label. Tap areas are at least 48 by 48. Layouts hold at 200% text size. Movement is reduced when the device asks for it. Keyboard focus is visible in the web gallery.

## 7. Places kept for later

| Feature | Where it goes | Issue |
|---|---|---|
| People | Navigation, after Favorites | #99 |
| Highlights, including "a year ago" | Cards above the timeline, and a side bar item | #100 |
| Slideshow | Play button on Highlights cards and in the viewer | none yet |
| Trash | Settings; then bulk delete in selection | #107 |
| Web search | The search bar appears | #103 |
| Upload in the web gallery | Main button at the top of the side bar | none yet |
| Admin screens | Settings | #105 |

## 8. Server changes

Two, both small.

1. **Favorites:** a yes/no field `favorite` on `assets`, off for existing photos. The rule that lets an owner update their own asset already covers it. In a future shared space only the owner could mark a photo; if each person should have their own favorites there, it becomes a separate collection then.
2. **Months and years:** `GET /api/nenapu/timeline/months`, signed in only, returns each month with its number of items and a cover, for the caller's own assets. The app sends its offset from UTC so months match what the timeline shows; photos taken within an hour of midnight at a month's end can be counted in the neighbouring month when clocks have changed. Jumping to a date uses the existing list with a date filter. Photos without a date use their upload date, as the timeline does.

An updated app on an older server hides Favorites and Years instead of showing errors.

## 9. Build order

Each step is one issue, one branch and one pull request, and leaves the app usable.

1. `nenapu_ui`: theme, font and shared widgets, used by the existing screens. The package's checks are added to the App workflow.
2. Frame: navigation, header, Settings, and Backup moved out of the bar. Two items (Photos, Albums) until step 5.
3. Photos and Albums, with columns by width, small tiles and selecting.
4. Viewer, Search, Backup and Sign-in.
5. Favorites, server and app. The heart in the viewer, on tiles and in selection arrives here, not in steps 3 and 4.
6. Months and Years, server and app.
7. Check on Santosh's phone and in a browser, from one APK built by hand.

This plan should not delay first-run setup (issue #105), which Santosh wants first. Step 1 and #105 can be done in either order; building #105's screens after step 1 saves restyling them.

## 10. How it is checked

- Tests for each package widget in light, dark and at 200% text size; layout tests at 390, 900 and 1360 wide.
- The app's existing tests keep passing. Those that look for the Backup tab change with step 2.
- Go tests for both server changes, including that one account cannot see or change another's.
- Scrolling a library of several thousand photos on Santosh's phone, before and after step 3.

## 11. Calls made by Claude, to check while reading

- Square tiles instead of the staggered grid (section 2).
- Years as cards. The prototype shows a grid under each year, which is a very long scroll for a large library.
- No bulk delete before Trash.
- Album rename and delete move into the album page.
- Dark colours: the prototype has none.
- Quiet text slightly darker than in the prototype, so it stays readable on mint.
- One favorite mark per photo, not per person.
