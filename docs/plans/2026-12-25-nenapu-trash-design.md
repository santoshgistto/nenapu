# Nenapu: trash

Date: 2026-12-25 · Status: approved by Santosh, 2026-12-25 · Issue #107 · Builds on [design.md](../design.md)

## 1. What and why

Today Delete removes a photo from the server at once and for good. One wrong tap can lose the only copy. With a trash, deleting is safe and quick, and several photos can be deleted together, which was held back until now.

**Goals**
- A deleted photo can be brought back for 30 days, exactly as it was: date, favorite, albums, people, search.
- While it is in the trash it appears nowhere else.
- It works for every client, also an app that was not updated.

**Not included:** a trash for albums (deleting one never deletes photos), deleting from the phone's own gallery, choosing the number of days, undoing "Delete forever".

**Would make it a failure**
- A photo that cannot be brought back within the 30 days.
- A deleted photo turning up in search, People, an album or a memory.
- The next backup putting a deleted photo back in the timeline.

## 2. Approaches

| How it is stored | Trade-off | Decision |
|---|---|---|
| A date on the photo, `trashed_at` | The files and everything linked to the photo stay where they are, so restoring is one change. Every place that reads photos has to leave it out | **Chosen** (suggested in the issue) |
| Move it to a collection of its own | Nothing can forget to leave it out; albums, faces and search data would have to be packed and unpacked, and files moved | Rejected |

| What Delete does on the server | Trade-off | Decision |
|---|---|---|
| The existing delete request moves to the trash | Safe for old apps and scripts too. Deleting for good needs its own request | **Chosen** |
| A new request; the old one still deletes for good | An app that was not updated keeps losing photos | Rejected |

## 3. What is shown

**Deleting** in the viewer needs no question any more: the photo goes, and a notice says "Moved to trash" with **Undo**. The viewer closes, as today.

**Several photos:** wherever photos can be ticked (Photos, Albums, Favorites, People) the bar gets Delete, with the same notice: "12 moved to trash". In an album this is beside "Remove from album", which only takes them out of it.

**Trash** is a page in Settings, with the number of photos and their size.

```
←  Trash                                   ⋮ Empty trash
Photos are deleted for good after 30 days.
They still use 1.2 GB on your server.

[photo]   [photo]   [photo]   [video]
29 days   29 days   12 days   1 day
```

- Most recently deleted first. A tap ticks a photo; the bar then has **Restore** and **Delete forever**. A photo has to be restored to be opened in full.
- "Delete forever" and "Empty trash" ask first: "Delete 12 photos forever? This cannot be undone. Copies on your phone stay there."
- Empty: "Trash is empty".

**On an older server** nothing changes: Delete asks first and says that it cannot be undone, there is no Trash page, and no deleting of several photos.

**Accessibility:** a tile says "Photo, deleted for good in 12 days".

## 4. How it behaves

| Situation | What happens |
|---|---|
| Restored | Back in the timeline at its date, in its albums, with its people, favorite and search data |
| In the trash | Not in Photos, Months, Years, Albums (nor their counts and covers), Favorites, Search, People (nor their counts, covers and questions), nor later in memories. Not scanned |
| Somebody's only photos are in the trash | They leave the People page, and come back with their name when a photo is restored |
| An album's cover is in the trash | The album shows its icon until another cover is set or the photo is back |
| The phone backs up the same file | The server says it has it. It stays in the trash and is not uploaded again |
| After 30 days | Deleted for good, with its files and everything linked to it. If the file is still on a phone that is set up anew, it is backed up again, as today |
| The photo is open on another device | It can still be seen there until the list is refreshed |
| An account is removed | Its trash goes with it |

Faces in trashed photos still help to recognize people, since the match itself was right.

## 5. Server

- `assets.trashed_at`, empty for all existing photos. Only the server sets it.
- **Rules:** lists of `assets` and `album_assets` leave trashed photos out by themselves, for every client. A single trashed photo and its files can still be read by its owner, which the Trash page needs, and by nobody else.
- **Own queries** (months, search, people, questions) are changed one by one; a test goes through all of them with a trashed photo.
- **Requests** under `/api/nenapu/trash`: list, put in, restore, delete for good, empty.
- **Cleaning up** runs when the server starts and every 6 hours, a few at a time, so that a small machine that is often off still does it.
- Accounts in Settings keep counting trashed photos in the space an account uses, because they do use it.

## 6. Risks

- **A place that forgets to leave it out.** The test in section 5, and rules on the collections rather than in the app, are the answer.
- **A full disk** is not freed by Delete any more. The Trash page says how much it holds, and Empty trash frees it.
- **A wrong clock.** If a server's clock jumps ahead by weeks, the trash is emptied early. A Raspberry Pi without a clock can start weeks in the past, so that a photo deleted then would seem to be weeks old. The server looks every minute whether its clock has been put right, and corrects those dates. (Changed after the review; this said that it does no harm.)

## 7. Calls made by Claude, to check while reading

- 30 days, for everybody.
- No question before moving to the trash; Undo instead.
- A photo in the trash is not brought back by a new backup.
- Trash is in Settings, not in the bottom bar.
- Several photos can now be deleted at once.

## 8. Left to the builder

Layout details within `nenapu_ui`, how many are cleaned up at a time.
