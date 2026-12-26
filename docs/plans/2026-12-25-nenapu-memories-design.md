# Nenapu: memories and highlights

Date: 2026-12-25 · Status: approved by Santosh, 2026-12-25; built after Trash (#107) · Issue #100 · Builds on [design.md](../design.md)

## 1. What and why

Nenapu means "memory". Opening the app should now and then bring back something worth seeing: this day two years ago, a trip, Amma through the years.

**Goals**
- A row of cards above the timeline, on phones and in the web gallery.
- A few good photos in each, not forty of the same moment.
- Anything can be sent away for good with one choice.
- The first part works without any AI switch turned on.

**Not included:** notifications, a slideshow that plays by itself, music, place names, written titles beyond fixed patterns, rating how beautiful a photo is, memories that several accounts share.

**Would make it a failure**
- A day somebody wants to forget comes back after they sent it away.
- Cards full of screenshots, receipts and repeats.
- The timeline opens later than today.

## 2. Approaches

| Where it is worked out | Trade-off | Decision |
|---|---|---|
| On the server, when the app asks | Same cards everywhere, never a deleted photo. Some work on each opening | **Chosen by Santosh** |
| On the server, every night, stored | Opens fastest; needs a scheduler and has to be kept up to date with deletions | Rejected. The `memories` collection in design.md is not needed |
| On the phone | Phone and web show different things, and the web gallery cannot do it | Rejected |

| Choosing photos | Decision |
|---|---|
| What is already stored: favorites, faces, people, search vectors | **Chosen by Santosh** |
| Another model that rates photos | Only if the first gives poor cards on real photos |

## 3. What is shown

```
Photos
┌───────────┐ ┌───────────┐ ┌───────────┐
│  (photo)  │ │  (photo)  │ │  (photo)  │
│ 2 years   │ │ Trip      │ │ Amma      │
│ ago       │ │ 3–9 March │ │ through   │
│ 25 Dec    │ │ 2024      │ │ the years │
└───────────┘ └───────────┘ └───────────┘
Today                         25 December
```

- **The row** is the first thing in the Days view and scrolls away with it. With no cards there is no row and no empty space. The timeline does not wait for it; it appears when the answer is there, without moving photos the person has already scrolled to.
- **Order:** on this day, newest year first; then a trip; then a person. At most 8.
- **Tapping** opens the photos in the existing viewer, oldest first. Swiping stays within the card.
- **A long press, or the card's menu,** offers "Don't show this again".
- **Highlights** (not built yet) is a page with every trip and person card there is, not only today's. It is in the side bar on wide windows and behind "See all" beside the row on phones, whose bottom bar is full with four items. It arrives with trips; until then there would be nothing on it.
- Every card is a button with a label such as "2 years ago, 25 December 2024, 9 photos".

## 4. The kinds

**On this day.** For each earlier year: the photos taken on the same date. With fewer than 3, the days up to 3 before and after are taken too, and the title changes from "2 years ago" to "This week, 2 years ago". Still fewer than 3: no card. On 29 February other years use 28 February.

**Trips.** *Home* is the area (about 10 km) with photos on the most different days within six months before or after. A *trip* is two days or more in a row with photos over 50 km from home, where one day without photos does not end it, with at least 10 photos. Photos without a location in between belong to it. With fewer than 20 days of located photos nothing is guessed. Titles: "Weekend trip, March 2024" for up to three days that include a Saturday and a Sunday, otherwise "Trip, 3–9 March 2024". The row shows a trip in the week it began, in later years.

**A person through the years.** Named people only, with photos in at least 3 different years, this one included: the two best of each year. With more than six years there is one of each, and a second of the years that have the best to show, up to the 12 of a card; with more than twelve, twelve years from the first to the last. The row shows one person a day, taking turns, in its last place. Which photo is better goes by how clear this person's face is. Sent away, a person stays away when joined with another one.

Only photos with a date of their own count. A photo without one would come back on the anniversary of its upload.

## 5. Which photos

At most 12 in a card, 30 for a trip.

1. Leave out what must not appear (section 6), and pictures that are not memories: screenshots, documents, receipts.
2. Of shots that are nearly the same, keep the best.
3. Take the best of the rest, spread over the time the card covers, so that one lunch does not fill a trip.

*Better* means, in this order of weight: a favorite; a named person; a face that is clear and large enough; for the cover also upright faces rather than none. Videos may be in a card but are not its cover.

**Screenshots and documents** are recognized with the search vectors: the phone's search model turns "a screenshot of a phone" and similar phrases into numbers once, while Nenapu is built, and the server compares each photo with them. No model runs on the server.

**Without the search index** steps 1 and 2 use only time: of photos taken within 10 seconds, one is kept. Screenshots can then slip in.

Measured beforehand on public pictures (400 ordinary photos, 150 phone screenshots, 100 receipts): the middle setting leaves out 1, 148 and 100 of them.

**Trial, 2026-12-26,** on 20 days of Santosh's 847 photos: the middle setting took out every ticket, boarding pass and app screenshot and not one photo. The strictest took out pictures of a wedding. The limits are 0.93 alike for a repeat and 0.015 for a screenshot. Pictures of quotes and cards made to look like photos still get through.

The trial also showed that none of the photos has a location, and that photos without a date of their own carry the day they reached the phone. Trips wait for the first; the second puts old photos on the wrong day.

## 6. What never appears

- **Sent away:** "Don't show this again" stores the days of the card. Photos from those days are left out of every later memory, of any kind and in any year. When the anniversary itself was sent away, the week around it makes no card that year either. For a person's card it stores the person. A notice offers Undo, and Highlights has "Show hidden memories again", which clears all of it.
- **Hidden people:** photos with somebody hidden on the People page.
- **Deleted photos,** and later anything in the trash.
- Anything of another account.

## 7. Server

- `GET /api/nenapu/memories?date=2026-12-25&offset=-300` returns today's cards; `all=1` returns the Highlights page. The app sends its own date and clock, as it does for months.
- A card has `kind`, dates, the person if any, the number of photos it was chosen from, and the chosen photos. The app writes the titles, so that they can be translated.
- `POST` and `DELETE /api/nenapu/memories/hidden` send away and bring back.
- One new collection, `hidden_memories`: `owner`, `from`, `to`, `person`. Reached only through these routes; removed with the account or the person.
- Search vectors are read for the photos of a card only. The whole index is not loaded for this.
- An app on an older server shows no row.

## 8. Risks

- **Poor choices.** The trial decides. If they stay poor, the honest step is the rating model rejected in section 2.
- **Small or young libraries** see few cards. That is right; nothing is invented to fill the row.
- **Locations.** The app sends them, but nobody has checked how many of Santosh's photos have one. If few do, trips are postponed.
- **Speed on a Raspberry Pi** is not known. The target is an answer within 300 ms for 100,000 photos on the build machine; above that, trips are kept in memory until photos change.

- **Measured,** 100,000 photos on the build machine: 5 ms for the days, 0.6 s with half of the photos showing 20 named people. That is over the target, for a library far larger than Santosh's; the timeline does not wait for it.

## 9. Calls made by Claude, to check while reading

- Sending away a card hides its days for every kind of memory, not only that card.
- At least 3 photos for a day, 10 for a trip, 3 years for a person.
- 50 km from home makes a trip.
- Unnamed people get no card.
- Highlights is not in the phone's bottom bar.
- Trash (#107) is built first.

## 10. Left to the builder

Sizes and movement of the cards within `nenapu_ui`, the exact phrases for screenshots, how home is computed as long as section 4 holds.
