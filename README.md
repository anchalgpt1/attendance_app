# Site Attendance

A Flutter app (Android and iOS) for supervisors and managers to record worker
attendance on construction sites. Anyone signs in with a name. From the home
screen they can **Register user**. A worker is either *registered* (has a
photo) or *partly registered* (name and code only, no photo yet); see
Registering a worker below. To mark attendance a supervisor opens a site, adds workers to the
site's list, taps a worker and takes their photo. The app compares it with
that worker's registered photo on the phone; if it does not match, the
supervisor types the worker's code instead. The first mark of the day is
**In**; the next is **Out**, where the supervisor also enters refreshments,
daily expense and advance amounts. Photos that do not match are kept for
audit. Marking works offline and syncs when the phone is back online.

## Firebase setup

This repo is already configured for the Firebase project
`attendance-app-d3a5a`: `lib/firebase_options.dart`,
`android/app/google-services.json` and `ios/Runner/GoogleService-Info.plist`
all point at it. For that project only steps 3-5 below are needed.

To use a **different** project instead:

1. Create a Firebase project.
2. Add an **Android** app with package `com.app.attendance_app` and an **iOS**
   app with bundle id `com.app.attendanceApp`. Run `flutterfire configure`
   (choosing the new project) to regenerate `lib/firebase_options.dart`, and
   replace `google-services.json` / `GoogleService-Info.plist` with the new
   project's files.
3. **Authentication** -> Sign-in method -> enable **Anonymous**.
4. **Firestore Database** -> create in production mode (pick a region close to
   your users, e.g. `asia-south1`).
5. **Firestore** -> **Rules** -> paste the contents of `firestore.rules` ->
   **Publish**.

## Data (Firestore)

All collection names start with `ATTENDANCE_`.

| Path | Fields |
|---|---|
| `users/{uid}` | `name`, `role: "supervisor"` or `"manager"`, `createdAt` |
| `sites/{siteId}` | `name`, `quotationNumber`, `city`, `createdByUid`, `createdByName`, `createdAt` |
| `employees/{employeeId}` | `name`, `employeeCode`, `faceEmbedding`, `embeddingModel`, `consentGiven`, `consentAt`, `createdByUid`, `createdByName`, `createdAt` (older records may also have `updatedAt`, `updatedByUid`, `updatedByName`) (no `siteId`: workers are not tied to a site). A partly registered worker (added by a manager without a photo) has an empty `faceEmbedding` and `consentGiven: false`, and no `employeePhotos` doc. A supervisor later adds or replaces the photo. |
| `employeeCodes/{code}` | `employeeId`, `createdAt`. Looks up a worker from their code (upper case, no spaces). A code stays reserved to its worker even if they later change code. |
| `employeePhotos/{employeeId}` | `photo` (JPEG bytes; separate so lists stay light) |
| `attendance/{employeeId}_{yyyy-MM-dd}` | `employeeId`, `employeeName`, `siteId`, `siteName` (the site where the worker was marked in), `date`, `inAt`, `inServerAt`, `inByUid`, `inByName`, `inMethod` (`photo` or `code`), `inScore` (photo only), then once marked out the same `out*` fields plus `refreshments`, `dailyExpense`, `advance` (amounts, 0 or more). Records made before this change have no method and count as photo. |
| `siteWorkers/{siteId}_{employeeId}` | `siteId`, `employeeId`, `employeeName`, `employeeCode`, `addedByUid`, `addedByName`, `addedAt`. A worker on a site's list; created once, never edited or deleted, and only for a registered worker (non-empty `faceEmbedding`). **Republish the rules** for this collection. |
| `photoMismatches/{autoId}` | `action` (`in`/`out`: a mark-in/out photo that did not match the worker), `employeeId`, `employeeName`, `siteId`, `siteName`, `quotationNumber`, `supervisorUid`, `supervisorName`, `attemptedAt`, `serverAt`, `score`, `threshold`, `photo`. Older records may have `action: identify` with `reason` (`noMatch` or `rejected`) from the removed find-by-photo flow. |

`inAt`/`outAt` are the phone's clock; `inServerAt`/`outServerAt` are server
time, so a phone with a changed clock can be spotted. The rules allow creating
records and adding the single mark-out; attendance cannot be edited or
deleted from the app. Workers are never edited or deleted from the app.

## Supervisors and managers

**Supervisors** take or replace workers' photos (Register user), mark
attendance (In, Out, amounts) and register sites.

**Managers** create workers (name, code, optional photo) and view and
download attendance, but cannot mark anyone in or out and cannot create
sites. They see **View attendance** on the home screen instead of **Mark
attendance**. The security rules enforce this by
checking the `role` on the person's `ATTENDANCE_users` document.

**Registering a worker (Register user)**

A worker is in one of two states:

- **Registered**: has a name, a code and a reference photo. Can be added to a
  site and marked.
- **Partly registered**: has a name and a code only. Cannot be added to a
  site until a supervisor takes their photo.

*Manager.* **Register user** shows a form. Name and employee code are
required; the photo is optional. Consent is asked only once a photo has been
taken, and is required to register with one. If the photo fails ("Could not
read photo" and similar), **Clear photo** removes it so the worker can be
registered without one (partly registered) or retaken. A new photo needs
fresh consent. Codes may contain only letters, numbers, `-` and `_`.

*Supervisor.* **Register user** shows a search for an existing worker (name or
code).

1. Pick a **partly registered** worker: take the photo, tick consent and tap
   **Register**. They become registered.
2. Pick a **registered** worker: the screen shows the red "User is already
   registered". Tap **Re-register**, take a new photo, tick consent and tap
   **Save**. This replaces the photo.
3. The name and code are shown read-only and never change here.
4. If the photo matches another registered worker with the same name
   (ignoring case and extra spaces), the app refuses with "Already
   registered: <name> (<code>)" and saves nothing. A photo match with a
   different name does not block.

A code that already belongs to a worker (including one they used before) is
refused with "Already registered: <name> (<code>)" when a manager registers.
Only supervisors can add or replace the photo of an existing worker.

**Marking attendance (supervisor)**

1. Home -> **Mark attendance** -> open a site. The site shows its workers,
   each with today's status (In / Out time, or "Not marked"). A worker
   marked in at another site today shows that site, e.g. "In 9:02 AM at
   Site A".
2. To add a worker, type part of their name or code in **Search name or
   code**, pick them and tap **Add to site**. Only registered workers are
   listed; a partly registered worker must first get a photo through
   **Register user**. A worker can be on any number
   of sites and stays on the list.
3. Tap a worker. Their registered photo, name, code and today's In/Out are
   shown. Offline, the registered photo may not be available: confirm the
   name and code with the worker.
4. **Take photo**. The photo is compared with that worker's registered photo
   only.
   - Match: tap **Mark In** or **Mark Out** (within 2 minutes of the photo).
   - No match ("Photo does not match") or "Could not read photo":
     **Retake photo**, or tap **Mark by code** and type the worker's code;
     **Mark In** / **Mark Out** works only when the code is this worker's.
5. The first mark of the day is **In**; the second is **Out**, with the three
   amounts (each box starts at 0 and must not be left empty). After that the day is complete. Photo or code
   is saved with each mark.

**Making someone a manager**

1. The person installs the app and signs in with their name (this creates their
   profile as a supervisor).
2. Firebase console -> Firestore Database -> `ATTENDANCE_users` -> open their
   document (find it by name).
3. Change `role` from `supervisor` to `manager` and save.
4. The app switches to the manager screens automatically; reopening it is
   not needed.

The `role` value must be exactly `supervisor` or `manager` (lowercase). Any
other value shows the supervisor screens but every save is blocked.

A manager who reinstalls the app or changes phone gets a new sign-in and a new
profile as a supervisor, so they must be made a manager again (steps 2-3 on
their new document). The old document can be left alone.

**What a manager sees**

- All sites. Inside a site, today's attendance: each worker marked so far,
  with their In and Out times.
- Reports downloaded as an Excel file (`.xlsx`) for one site (**Download
  previous days** inside the site) or for all sites (the download button on
  the Sites screen), over a date range. Open it in Excel or Google Sheets.

**Offline marks:** supervisors should open the app with internet after each
shift. Download after that; otherwise attendance marked offline may be
missing from the file.

**Excel columns (interim layout):** `Date`, `Site`, `Employee code`,
`Employee name`, `In time`, `In by`, `In method`, `Out time`, `Out by`,
`Out method`, `Refreshments`, `Daily expense`, `Advance`. There is one row
per attendance record, sorted by date, then site, then name. Workers with no
record on a day get no row (there are no Absent rows). `Out` columns are
blank if the worker was never marked out. The layout may change.

**Date rules for downloads**

- Only the last 6 months can be downloaded.
- Today can never be chosen (the day is not finished yet).
- The default date is yesterday.

## Indexes

Today's attendance for a site and site reports over a date range need one
composite index on `ATTENDANCE_attendance`: `siteId` + `date` (both
ascending). It is listed in `firestore.indexes.json`. The all-sites report
and a supervisor's site list (which shows a worker marked in at another site
as "In 9:02 AM at <site>") filter on `date` alone and need no composite
index. Create the index
either by:

- Console: https://console.firebase.google.com/project/attendance-app-d3a5a/firestore/indexes
  -> **Composite** -> **Create index**, collection `ATTENDANCE_attendance`,
  fields as above (ascending), query scope **Collection**. Wait until it
  shows **Enabled**; or
- CLI: `firebase deploy --only firestore:indexes`.

If an `employeeId` + `date` index was created earlier, it is no longer used
and can be deleted in the console.

## Rules update

`firestore.rules` changed (managers can register workers; new worker-code,
amount, site worker list and mark-in/out mismatch rules; photo updates are
supervisors-only; consent is required whenever a worker has a photo). It
**must be republished**: paste `firestore.rules` -> Firestore -> Rules -> **Publish**.
Until you do, workers cannot be added to a site ("Add to site" is denied),
managers cannot register workers without a photo, supervisors cannot add or
replace photos, and the app cannot register workers with codes or mark out
with amounts.

## Reviewing failed matches

Firebase console -> Firestore Database -> `ATTENDANCE_photoMismatches`. Each
record is a mark-in or mark-out photo that did not match the worker the
supervisor picked from the site's list. It has that worker, the `action`
(`in` or `out`), the `score` and the `threshold` it fell below, the photo,
the site and the supervisor. Older records may have `action: identify` and a
`reason` (`noMatch` or `rejected`) from the removed find-by-photo flow.

## Face model

`assets/models/mobilefacenet.tflite` (MobileFaceNet, MIT-licensed source repo,
Apache-2.0 upstream). Source, checksum and licence text are in
`assets/models/README.md`. The model weights were trained on public face
datasets whose own licences may restrict commercial use; review this before
commercial deployment.

## Match threshold

`matchThreshold` in `lib/face/face_matcher.dart` (currently `0.60`) is the
minimum cosine similarity counted as a match. Raise it to reject more
look-alikes (more false rejections); lower it to accept more (more risk of a
wrong person passing). It has **not yet been tuned on real devices**; see the
checklist below.

Stored face embeddings are tied to the crop and model that made them
(`embeddingModel`, currently `mobilefacenet-v1-sq20`). If the face crop or the
model is changed, bump `modelId` in `lib/face/tflite_face_matcher.dart`;
workers registered before the change then no longer match a photo. Mark them
by code, or have a supervisor use **Register user** -> **Re-register** to
take a new photo.

## Before going live

- [ ] **Publish the rules**: paste `firestore.rules` -> Firestore -> Rules ->
      **Publish** (they changed on this branch; see Rules update above).
- [ ] **Create the composite index** (see Indexes above).
- [ ] **Open a downloaded report in Excel or Google Sheets** and check it reads
      correctly.
- [ ] **Rules Playground checks** (Rules tab -> Rules Playground):
  - a supervisor creating their own `ATTENDANCE_users/{uid}` doc with
    `role: "supervisor"` -> allow
  - changing that doc's `role` -> deny
  - a second create of the same attendance id -> deny
  - a second mark-out on the same attendance doc -> deny
  - a `photoMismatches` create with someone else's `supervisorUid` -> deny
  - an attendance or site create by a user whose `role` is `manager` -> deny
  - an employee create by a manager -> allow
  - an employee update by a manager -> deny
  - a supervisor update that changes `name` or `employeeCode` -> deny
  - an employee create with an empty `faceEmbedding` and `consentGiven: true`
    -> deny
  - an `employeePhotos` write for a partly registered worker without an
    employee update in the same batch -> deny
  - a `siteWorkers` create for a partly registered worker (empty
    `faceEmbedding`) -> deny
  - an `employeeCodes` create for a code that already belongs to another
    worker -> deny
- [ ] **Tune the threshold on a real phone**: register 3 or more people, take
      5 match photos of each, plus photos of other people in different light.
      A debug build prints a `face score 0.xxx (threshold 0.6)` line via
      `debugPrint` for every compared photo (visible in `flutter run`, Android
      logcat or the Xcode console). Scores are also saved in Firestore:
      `inScore`/`outScore` on `ATTENDANCE_attendance` docs and `score` on
      `ATTENDANCE_photoMismatches` docs. Set `matchThreshold` midway between
      the lowest same-person score and the highest different-person score,
      then record the scores and chosen value here.
- [ ] **Enable Firebase App Check** (Play Integrity on Android, App Attest on
      iOS) and enforce it for Firestore. Everyone signs in anonymously, so
      without App Check anyone with a copy of the app (or the API key) can
      read worker photos and attendance.
- [ ] **Check an Android release build on a device**:
      `flutter build apk --release`, install it on a phone and test
      registering and marking (release builds are shrunk by R8, which tests
      on the computer do not exercise).
- [ ] **Check an iOS release build on a device**: `flutter build ios --release`
      and test registering and marking on the phone.

## Development

```
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```
