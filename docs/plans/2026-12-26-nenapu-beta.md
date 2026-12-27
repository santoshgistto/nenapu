# Nenapu: the first beta

Date: 2026-12-26 · Status: steps 2 and 3 built on 2026-12-26; step 1 and section 5 wait for Santosh · Tracking issue #266, milestone **Beta 1**

## 1. What it is for

A few people who are not Santosh run their own Nenapu with their real photos, and tell us what goes wrong. The beta answers two questions: can somebody else install and keep it running, and does it hold their photos safely?

**It is ready when**
- somebody who has never seen Nenapu gets from the README to a finished first backup without help
- Santosh has used the same build for a week, and nothing was lost or doubled
- an update installs over the last version, on the phone and on the server, and no photo is lost
- a copy of the server has been restored and compared

**Would make it a failure:** a tester loses a photo, or a stranger sees one.

## 2. What is in it

| In | Not in |
|---|---|
| Server for Raspberry Pi, Intel/AMD Linux, Apple Silicon Mac | Windows, Docker |
| Android 10 and newer, as a file to install | iPhone (#255), Google Play (#257), Mac app (#256) |
| Web gallery: look, albums, people, memories, trash | Upload (#253) and search (#103) in the browser |
| Backup, search, people, memories, trash, editor, accounts | Trips (#206), similar photos (#101), shared spaces (#258), import (#252) |

No new features before the beta, except what keeps photos safe or lets people report problems.

**No backward compatibility until the stable release** (Santosh, 2026-12-26). App and server are updated together; when their versions differ, the app says so and waits (#234). Code for older versions is removed, and none is added. An update may drop what can be made again, such as the search index or groups of faces, and its release notes say so. Photos and videos themselves are always kept (#235).

## 3. The order

1. **Santosh's own library is right.** The first signed APK, the finished backup, and one look on the phone at each part that was so far only tested by us.
2. **Nobody loses a photo.** Backup that stops unnoticed, restore, updates, a full disk, the security check.
3. **Fit for other people.** Version numbers, publishing, reports, the way in from outside the home.
4. **Tried by others.** A large library on a Raspberry Pi, an install with only the README, other phones.
5. **Beta 1.** A release candidate for a week, then `v0.1.0-beta.1`.

Steps 2 and 3 can start now. Step 1 needs Santosh's phone, and step 4 needs other people and machines.

The issues of each step are listed in #266. A problem found on the way joins the milestone only if it can lose photos, show them to others, or stop somebody from installing or backing up.

## 4. Found while planning

Put right since, but for the size of the history. Publishing by tag is built and waits for the signing key to be tried.

- **Background backup ends after a week** in which the app was not opened, without a word (#244). This is the most serious one.
- **Nothing slows down guessing passwords** (#238).
- **Restoring a copy has never been tried** (#236), nor has publishing by tag (#233).
- **No version anywhere:** the app always says 1.0.0+1, the server says "(untracked)" (#232).
- **The repository** has no passwords, keys or family photos by name or pattern. Its history carries about 80 MB of build output (#247).

## 5. Decisions for Santosh

| Question | Proposal | Why |
|---|---|---|
| Who? (#231) | 5 to 10 invited people who already run something at home | Enough to find what we cannot see, few enough to help each one |
| Public repository? (#231) | Yes, just before the beta, after the closer look in #247 | Testers can download and open issues without being added one by one, and Actions minutes are free. It is AGPL and meant to be open source. It cannot be taken back |
| Firebase? (#106) | Not in the first beta; "Report a problem" instead (#245) | A self-hosted photo app that reports to Google would surprise the very people who want one |
| The name? (#248) | Check app stores, domains and trademarks first | A later change means a new app id, and everybody installs anew |

## 6. After the first beta

Milestone **After the beta** holds the rest. Proposed first: similar photos cleanup (#101), then import from Google Photos and iCloud (#252), as that is where most people's photos are.

A fix for lost or exposed photos goes out as a new beta at once. Everything else is collected.
