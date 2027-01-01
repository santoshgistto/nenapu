# Sample photos for the demo

One web page to pick photos that a public demo of Nenapu may show, and to download them to a phone. It is not part of the app.

1. Open the page in the phone's browser.
2. Go through the groups, or search, and tap the photos you want.
3. **Download**: the ticked photos are saved to the phone. Allow the browser to download several files if it asks.
4. Open Nenapu and back up. Turn on **Search index** so that the photos can be found by description.
5. **Credits** gives the list of who made each photo. Put it in the repository next to the demo.

## What it does

- It searches [Wikimedia Commons](https://commons.wikimedia.org) for JPEG photos of at least 1920 pixels across whose licence is CC0 or public domain, taken in 2000 or later, and shows nothing else. Scans of paintings and maps are left out as well as words can do that. Look at a photo's page (the line under it) when in doubt: the licence there is what counts.
- A downloaded photo is at most 1920 pixels wide.
- Each file gets a made-up date between 2023 and 2026, always the same one for the same photo, so that the timeline and memories have something to show. It is also in the file's name.
- When Commons knows where a photo was taken, that place is written into the file. No place is made up.
- What is ticked is remembered in this browser only.

## People

Leave out photos in which somebody can be recognised, children above all: a licence for the picture says nothing about what the person in it agreed to. The page leaves out results that say they show children or are portraits, but it cannot see what is in a picture, so whoever ticks decides. For People, use photos of people who said yes.

## Run it

It is three files and needs no build. Any web server will do, for example:

```sh
cd tools/sample-photos && python3 -m http.server 8000
```

The tests of the part that writes the date, with Node 22 or newer: `cd tools/sample-photos && node --test`.
