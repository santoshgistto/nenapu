# Nenapu: people

Date: 2026-12-24 · Status: approach, models and strictness approved by Santosh, 2026-12-24 · Issue #99 · Builds on [design.md](../design.md)

## 1. What and why

Open a person and see all their photos. Nenapu groups photos by the faces in them; people get names, and mistakes are easy to put right.

**Goals**
- A People section on phones and in the web gallery.
- Name, join, hide, and correct one photo or many.
- What a person has corrected stays corrected.
- The server stays one Go binary with no AI model in it.

**Not included:** faces in videos, searching for a name together with a description ("Amma at the beach"), sharing people between accounts, scanning while the app is closed, scanning in the browser.

**Would make it a failure**
- Relatives mixed in one group often enough that people stop trusting it.
- A question that comes back after it was answered.
- Face data that cannot be removed.

## 2. Approaches

| Where and how faces are grouped | Trade-off | Decision |
|---|---|---|
| On the server, each new face joins the closest group | Every device sees the same groups, and nothing named moves by itself. The order photos arrive in can leave one person in two groups | **Chosen** |
| On the server, everything regrouped regularly | Tidier groups, but photos move after people have been named | Rejected |
| On the phone | No work for the server, but two phones give two answers | Rejected |

| When Nenapu is not sure | Trade-off | Decision |
|---|---|---|
| Strict: leave it apart and ask | One person may start as several groups | **Chosen by Santosh** |
| Loose: put it in the closest group | Fewer groups, but mixed ones are more work to separate | Rejected |

| Models | Decision |
|---|---|
| YuNet and SFace (OpenCV Zoo, MIT and Apache 2.0) | **Chosen by Santosh** |
| ML Kit (Google) | Finds faces but does not tell people apart; no macOS version |
| InsightFace | Models are for non-commercial research only |

## 3. What was measured

2026-12-24, on the build machine (x86, two cores), with 6 photos of 4 adults. It shows that the models work, not how good groups will be in a real library.

| Finding | Result |
|---|---|
| Same person, three pairs of photos | Likeness 0.74 to 0.80 |
| Different people, highest pair | 0.29 |
| Faces about 35 pixels wide | Still told apart well: 0.67 or more against 0.18 |
| Faces 14 pixels wide | Not told apart reliably: 0.30 for one same-person pair, 0.28 for different people |
| Finding faces in a 960 pixel copy | Found every face that is 18 pixels wide in the 1440 copy |
| ONNX Runtime without OpenCV | Same faces, same vectors |
| Time per photo at 960 pixels | 17 ms to find faces. About 9 ms per face to read it, measured through OpenCV |

**Not measured here:** side views, speed on a phone. Children and relatives: see the trial in section 5. OpenCV publishes 99.60% for SFace on its easiest test and 91 to 95% on tests with side views and age gaps, and 0.363 as the likeness from which two faces count as the same person. Its tests compare pairs; a library compares every face with thousands, so grouping needs a higher bar.

## 4. How it works

1. **The phone reads the photo** as a 1440 pixel copy: its own file when the photo is on the phone, the server's preview otherwise (Wi-Fi rules as for the search index). The 448 pixel copy used for search is too small to recognize faces in group photos.
2. **YuNet finds the faces** in a 960 pixel version. Each face is straightened, cut out of the 1440 copy at 112 by 112, and **SFace** turns it into 128 numbers.
3. **The phone sends** each face's place in the photo, its size, its score and its numbers. The photo is marked as looked at, also when it has no faces.
4. **The server groups** the new faces (section 5).

Photos already in the search index are looked at once more for faces. The two switches do not depend on each other. When both are on, the search index goes first, because running both at once would only slow the phone down.

## 5. Grouping

- **Likeness to a person** is the average of the face's three best matches among that person's faces. It is not measured against an average face, so one name can hold a baby and the same child at six.
- **Joins a person** when the likeness is at least **0.60**, and no other person is within 0.05 of it.
- **Starts a new person** when three faces from three photos all match each other at 0.60 or more. Until then a face waits, unseen. Strangers in the background mostly stay there.
- **Asks** when the likeness is between **0.50** and 0.60 (0.363 at first; in a report from Santosh's phone, all 56 questions under 0.50 were about different people), or two people are too close to call.
- **Never the same person twice in one photo,** unless someone says so by hand. This keeps siblings who are photographed together apart.
- **Small or unclear faces** (under 35 pixels wide in the 1440 copy, or a score under 0.8) are kept and can be named by hand, but are neither grouped nor used as examples.
- **A face that has a person is never moved by Nenapu.** Only a person can move it.

0.60 comes from a trial on Santosh's family photos on 2026-12-25 (479 faces, 402 of them clear enough to group):

| Join from | Faces grouped | Seen in the groups |
|---|---|---|
| 0.45 | 274 | Different children together in two groups; one mixed group of men |
| 0.50 | 264 | Different children together in one group; adults apart |
| 0.55 | 258 | Different children together in one group |
| 0.60 | 253 | None seen; the children are in more groups, and Nenapu asks about them |

Adults were recognized with masks and sunglasses, and over four years. This is one family, and 0.60 was the strictest level tried, so there is no measured room to spare. 0.05 has not been varied. Both live in one place in the server and can change later without scanning again.

## 6. Screens

**People**, after Favorites. It appears once there is somebody in it, or when the switch is on, so nobody meets a menu item that does nothing.

```
People                                    ⋮ Show hidden
┌ Same person?   (face) (face)      Yes   No ┐
(Amma)     (Ravi)     (Add name)  (Add name)
 412        198          37           12
```

Named people come first, then the rest, each by number of photos. One question shows at a time; answering brings the next.

**A person.** The usual photo grid. The menu has Rename, Join with…, Change cover and Hide. Selecting photos adds "Not Amma" to the usual actions. Typing a name that exists offers to join the two.

**Viewer.** Details list the people in the photo as round pictures with names. Tapping one offers: open, someone else, not this person. A face with no name yet offers "Add name".

**Settings.** "Group people", off by default, below the search index. Turning it on says: a 39 MB download, photos are looked at on this phone, and what it learns about faces is stored on your own server. Turning it off asks whether to keep the people found so far or delete all face data. Deleting covers the whole account, names included; the text says so, and that another phone with the switch on would start again.

Empty People page while scanning: "Looking for people", with the count. Nothing found: "No people yet. Somebody appears here once they are in three photos."

**Accessibility** as in the rest of the app: every face has a label ("Amma, 412 photos", "No name, 37 photos").

## 7. Data

- `assets` gains `face_state`: looked at or not. Only the server changes it.
- `faces`: `asset`, `box` (four fractions of the upright photo), `pixels` (width in the copy that was read), `score`, `model_id`, `vector`, `person` (may be empty).
- `people`: `space`, `name` (may be empty), `hidden`, `cover`.
- `people_answers`: what was answered with No: a face that is not a person, or two people who are not the same.

None of these can be read or written directly; the app uses routes that check the account. Vectors never leave the server again. Deleting a photo deletes its faces, and a person left without any face is removed, name included.

Face pictures are cut by the app from the preview it already has access to; none are stored.

`model_id` is `yunet-2026may+sface-2021dec-v1`. With a later model, faces are read again and keep their person by their place in the photo. That is not built now.

## 8. Risks

- **Children.** Users of similar apps report siblings ending up as one person. The strict setting, the one-per-photo rule and the trial on real photos are the answers; if they are not enough, the honest result is more questions.
- **Speed and heat on a phone** are not known (issue #98). Scanning can be switched off at any moment and carries on where it stopped.
- **SFace's training photos.** The model is licensed for commercial use, but its publisher does not say in the model's folder which photos it was trained on. Worth a proper look before Nenapu is sold.
- **Law.** Some countries treat face data as sensitive. It is off by default, stays on the owner's server and can be deleted. A public release needs a privacy text.

## 9. Calls made by Claude, to check while reading

- Somebody appears after three photos.
- One person at most once per photo, unless set by hand.
- Two people who both have names are never suggested as the same.
- A person with no photos left is removed.
- Hidden people are left out of the People page and of questions, but still collect their photos.
- Deleting face data covers the account, not only this phone.
- "Group people" is turned on for one account on one phone; somebody else who signs in there is asked on their own.
- Taking a face out of a person also answers whether its new group is that person.
- The newer YuNet file (May 2026), because it takes pictures of any size.

## 10. Left to the builder

Wording not given above, layout details within `nenapu_ui`, how the server keeps vectors in memory.
