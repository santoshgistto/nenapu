# Nenapu: complete originals, right dates

Date: 2026-12-26 · Status: approved by Santosh, 2026-12-26 · Issues #213 and #214 · Builds on [design.md](../design.md)

## 1. What is wrong

Found in the memories trial, on 847 photos backed up from a Pixel 10.

- **Locations are missing.** Nenapu never asks Android for access to them. Android then hands out each file with the location blanked, and that copy is what was backed up. The phone's own file is whole.
- **Some dates are wrong.** A photo without a date in the file gets the day it reached the phone. Photos of many years sit on 25 December 2026.
- **About 35 of that day have no picture to show.** Why is not known yet. Videos whose preview failed are the likely reason.

**Goals**
- What is backed up is the file as the camera wrote it, now and for what is already there.
- Nothing twice, nothing lost, and albums, people, favorites and search stay as they are.
- A date Nenapu is not sure of is not passed off as right.

**Not included:** changing a date by hand, showing places on a map, reading dates with AI, photos no longer on the phone.

**Would make it a failure:** a backed-up file replaced by a worse or a different one; every photo twice; backup stopping for somebody who refuses the location.

## 2. How a file is made whole

Android blanks a location in place: zeros, or the word `free` in videos, over the same bytes. The file keeps its length. So the server can check a replacement itself:

> A file is replaced only when the new one has the same length and differs only where the stored one has been blanked.

Anything else is refused and the stored file stays. Not even a fault in the app can then replace a photo by another one.

| Approach | Trade-off | Decision |
|---|---|---|
| Replace the file inside the existing record, with that check | Albums, faces, search data and favorites stay. The file is sent again in full | **Chosen** |
| Upload again as new photos and delete the old ones | No new server code; loses albums, people and favorites | Rejected |
| Send only the location and leave the file | Quick; the backed-up file stays incomplete for ever | Rejected as the only step, but done first, see below |

The place itself (`lat`, `lon`) is sent first, because it is tiny: trips can work long before the last video has been sent again.

**No duplicates.** A whole file has another fingerprint than its blanked copy. The server keeps the earlier one too, and answers "already here" to both. A phone where the location was refused therefore uploads nothing twice.

## 3. Where a date comes from

The first of these that gives one:

| | Example | Kept as |
|---|---|---|
| The file itself | the camera's date | `camera` |
| The file's name | `IMG-20220319-WA0001.jpg`, `Screenshot_20220319-101500.png` | `name` |
| When the file was last changed, if that is over a day before it reached the phone | | `file` |
| When it reached the phone | | `added` |

- The timeline uses whichever there is, as today.
- **Memories use only `camera` and `name`.** The other two are guesses.
- The details of a photo say "Date from the file name", or "Date not certain" for the last two.
- A name with only a day gets noon. A name's date before 1990 or in the future does not count.
- WhatsApp names carry the day a photo was sent, which is usually but not always the day it was taken.

Photos already on the server count as `camera` until the phone has looked at them.

## 4. What Santosh sees

**On the Backup page,** once, when there is something to repair:

```
Complete your backup
Photos backed up so far are missing where they
were taken, and some have the wrong date.
847 to check. Keep them on this phone until
this is done.
                                     [ Start ]
```

Android then asks for access. After that it runs like the backup: Wi-Fi only if so set, in the background too, and it carries on after a restart. It ends with the numbers: "612 completed, 121 dates corrected, 34 previews added, 5 no longer on this phone."

**Refused:** backup goes on as before. The Backup page says "Locations are not backed up", with a way to allow it. Dates are corrected all the same.

**New photos** are whole from the start. Android's question comes with the first backup.

## 5. Risks

- **Not tried on a phone.** How Android blanks a file is known from its source code, not from Santosh's files. If the check refuses them, nothing is harmed, and the app says how many were refused.
- **Time and data.** Every file with a location is sent once more. Files without one are not.
- **The app must not be reinstalled before it is done:** the phone's list of what was backed up is what links its files to the server's. Without it, whole files would arrive as new photos.
- **Photos will move in the timeline,** about a hundred of them, to their real dates.
- **Undoing it** means the copy of `pb_data` made beforehand.

## 6. Calls made by Claude, to check while reading

- Replacing files in place, guarded by the check, instead of adding new ones.
- Repair starts with a button and not by itself.
- "Date not certain" photos stay where they are now, and are kept out of memories.
- Missing previews are made in the same pass.
