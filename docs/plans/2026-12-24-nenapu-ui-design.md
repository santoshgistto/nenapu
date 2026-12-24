# Nenapu: new look and UI package

Date: 2026-12-24 · Status: approved by Santosh, 2026-12-24; follows Material Design 3 at his request since issue #128 · Builds on [design.md](../design.md)

## 1. What and why

The app works, but it looks like standard Material with Nenapu's colours. Santosh made a prototype (`nenapu-ui`) of how it should look on desktop and phone. This document turns that prototype into something that can be built on today's app and server, and adds the screens the prototype does not have.

**Goals**
- The app and the web gallery look like the prototype, in light and dark.
- One package, `nenapu_ui`, holds the look and the shared widgets.
- Wide windows get a proper layout.
- Moving between screens feels immediate, and never loses the person's place (section 7).
- Photos can be marked as favorites, and old photos can be reached quickly.

**Not included**
- People, Highlights, slideshow, web upload and web search. Each arrives with its own plan and takes a place already reserved here (section 8).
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
| Square tiles, as in the prototype | Tidy under day headings; uses the thumbnails the server already makes | **Chosen** (approved with this design) |
| Staggered, photos keep their shape (issue #104) | Shows whole photos, but each day ends in a ragged edge, and most days have few photos | Rejected for the timeline |

The prototype and issue #104 disagreed; this design follows the prototype. Whether #104 is closed or kept for album pages is still open.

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
- **Frame:** Material's navigation drawer, rail and bottom bar, header with search bar, rounded panel.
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

**Material Design 3:** navigation, search bar, buttons, fields, menus, dialogs and notices are the standard Material 3 widgets, in Nenapu's colours and font. Two things differ on purpose: the viewer's actions lie over the photo, and the colours do not follow the phone's wallpaper.

**Corners:** from Material 3's scale: panel 28, cards 12, tiles 4. Everything else keeps what Material gives it.

## 5. Layout

| Window width | Navigation | Columns (normal / small tiles) |
|---|---|---|
| Below 600 | Bottom bar | 3 / 4 |
| 600 to 839 | Rail, icon above label | 4 / 6 |
| 840 to 1199 | Rail | 6 / 8 |
| 1200 and over | Drawer that stays open | 6 / 8, more as the window grows so tiles stay under about 190 wide |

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

## 7. Navigation

Santosh reported that tapping to move around did not feel good. The app was run to find out why, on 2026-12-24: the web gallery in Chrome against a real server with 260 photos and a simulated home network (40 ms delay, 20 Mbit/s), and the phone app's screens in Flutter tests. It was not run on a phone.

**Found**

| What happens | Why | Seen in |
|---|---|---|
| Opening a photo first shows a blank light-grey page, then the photo | The viewer ignores the small picture already on screen and waits for the large one. Its waiting colour is the theme's light grey, on a black screen | Chrome |
| Opening an album shows an empty page with no name and a spinner, every time | The album and its photos are fetched one after the other, nothing is kept, and the name already known from the list is not used | Chrome |
| Back on the Albums or Backup tab closes the app | Tabs have no way back to Photos | Test |
| The timeline jumps to another place | After a backup, and on pull to refresh, everything loaded is replaced by the first 200 photos. With 600 loaded, the position moved from 26,982 to 9,740 | Test |
| In the web gallery the address does not change for a photo or an album, so refreshing or sharing the address loses the page | Pages are opened in a way the router leaves out of the address | Chrome |
| Tapping a photo gives no response until the next page appears | Tiles have no pressed state | Code |

**Suspected, not confirmed:** taps may lag on a phone while backup runs, because files are checksummed on the same thread that draws the screen. On a PC this caused no delay. It needs a phone to confirm; the change is small and safe, so it is made anyway.

**Ruled out:** tapping a photo twice quickly opens it only once. The browser's Back button returns to the right screen.

**How it should work**
- **Photos** open at once: the picture grows from its tile, on black, and sharpens when the large copy arrives. The photos on either side are fetched ahead, so swiping shows no blank page. Closing returns to the same tile.
- **Albums** open at once with their name, and with tile-shaped placeholders until the photos arrive. The two requests run together. An album opened before shows what it had, then updates.
- **Back** goes from any other tab to Photos first, and closes the app only from Photos.
- **Tapping the current tab** scrolls it to the top.
- **Refreshing** adds and removes what changed and keeps the place.
- **Web addresses:** every photo and album has its own address, which survives a refresh.
- **Tiles and cards** respond the moment they are pressed.
- **Movement** is short, about 250 ms or less, and is replaced by a plain fade when the device asks for less motion. Switching tabs has no slide.
- **Checksums** run off the drawing thread.

## 8. Places kept for later

| Feature | Where it goes | Issue |
|---|---|---|
| People | Navigation, after Favorites | #99 |
| Highlights, including "a year ago" | Cards above the timeline, and a side bar item | #100 |
| Slideshow | Play button on Highlights cards and in the viewer | none yet |
| Trash | Settings; then bulk delete in selection | #107 |
| Web search | The search bar appears | #103 |
| Upload in the web gallery | Main button at the top of the side bar | none yet |
| Admin screens | Settings | #105 |

## 9. Server changes

Two, both small.

1. **Favorites:** a yes/no field `favorite` on `assets`, off for existing photos. The rule that lets an owner update their own asset already covers it. In a future shared space only the owner could mark a photo; if each person should have their own favorites there, it becomes a separate collection then.
2. **Months and years:** `GET /api/nenapu/timeline/months`, signed in only, returns each month with its number of items and a cover, for the caller's own assets. The app sends its offset from UTC so months match what the timeline shows; photos taken within an hour of midnight at a month's end can be counted in the neighbouring month when clocks have changed. Jumping to a date uses the existing list with a date filter. Photos without a date use their upload date, as the timeline does.

An updated app on an older server hides Favorites and Years instead of showing errors.

## 10. Build order

Each step is one issue, one branch and one pull request, and leaves the app usable.

1. **Navigation fixes** (section 7), made to the app as it is today and tracked separately in issue #110. They do not depend on the rest of this plan.
2. `nenapu_ui`: theme, font and shared widgets, used by the existing screens. The package's checks are added to the App workflow.
3. Frame: navigation, header, Settings, and Backup moved out of the bar. Two items (Photos, Albums) until step 6.
4. Photos and Albums, with columns by width, small tiles and selecting.
5. Viewer, Search, Backup and Sign-in.
6. Favorites, server and app. The heart in the viewer, on tiles and in selection arrives here, not in steps 4 and 5.
7. Months and Years, server and app.
8. Check on Santosh's phone and in a browser, from an APK built by hand. One earlier APK after step 1 lets him judge the navigation on its own.

This plan should not delay first-run setup (issue #105), which Santosh wants first. Steps 1 and 2 are small enough to come before it, and building #105's screens after step 2 saves restyling them.

## 11. How it is checked

- Tests for each package widget in light, dark and at 200% text size; layout tests at 390, 900 and 1360 wide.
- The app's existing tests keep passing. Those that look for the Backup tab change with step 3.
- Tests for each navigation problem in section 7, written first and failing before the fix. The web gallery is checked in Chrome on the same simulated network.
- Go tests for both server changes, including that one account cannot see or change another's.
- Scrolling a library of several thousand photos on Santosh's phone, before and after step 4.

## 12. Calls made by Claude, to check while reading

- Square tiles instead of the staggered grid (section 2).
- Years as cards. The prototype shows a grid under each year, which is a very long scroll for a large library.
- No bulk delete before Trash.
- Album rename and delete move into the album page.
- Dark colours: the prototype has none.
- Quiet text slightly darker than in the prototype, so it stays readable on mint.
- One favorite mark per photo, not per person.
- Navigation fixes come first, before the new look.
