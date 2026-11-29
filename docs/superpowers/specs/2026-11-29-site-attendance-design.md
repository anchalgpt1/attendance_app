# Site Attendance with Face Match: Design

Date: 2026-11-29
Project: `/Applications/Projects/attendance_app` (Flutter, Android + iOS, Firebase)

## 1. Intent and why

A **supervisor** at a construction site marks attendance (in and out) for
the workers on that site from one phone. The aim is to **stop supervisors
from marking someone present who isn't actually at the site**: ghost
workers, a friend covering for someone, or inflated hours.

The control is a **face match**. When a worker is added, their photo is
taken and a face fingerprint (embedding) is saved. Every mark-in and
mark-out needs a fresh photo that matches it. Failed matches are recorded
with the photo so someone can review them later.

## 2. Goals

- Supervisor enters their name once (same screen as the Quote App), then
  sees all registered sites.
- Register a site: name, quotation number, city.
- Per site: list of workers ("employees"), add a worker with name and photo.
- Per worker: take a photo, match it on the phone against the registered
  face, and on a match show the date and time and enable **Mark in** or
  **Mark out**.
- On a mismatch: show "User photo does not match", keep the button off,
  and save a mismatch record (supervisor, worker, site, unmatched photo,
  date and time, in or out).
- Works with weak or no signal (Firestore offline cache; matching is
  on-device).

## 3. Non-goals (this version)

- **Manager / review screen.** Mismatches and attendance are viewed from
  the Firebase console for now. A manager flow comes later.
- **Liveness detection** (blink or head-turn). Later improvement.
- **Location / GPS check** against the site. Not wanted.
- **Saving the photo on a successful match.** Only failed attempts keep a
  photo.
- Night shifts crossing midnight. A day runs from local midnight to midnight.
- Automatic mark-out or correcting a forgotten mark-out.
- Workers using the app themselves. Only supervisors use it.
- **Checking a new worker's face against already-registered workers**
  (catching a supervisor who registers their own or a friend's face, or the
  same person twice). Deferred by the user. Marking compares only with
  that one worker's saved face.
- **Editing, removing or moving workers.** Workers do move between sites.
  For now a worker who moves is **added again as a new worker at the new
  site**. Fixes are made in the Firebase console.
- **Several phones marking the same site.** Normally one supervisor per
  site. If two offline phones mark the same worker, the first write to
  sync wins and the other is dropped by the rules. No extra handling.

## 4. Anti-goals (would count as failure even if it "works")

- The app can't be used without signal.
- A supervisor can pass the check using a photo picked from the gallery.
  The camera must be the only source, both at registration and at marking.
- Matched photos are stored.
- The same worker can be marked in twice on one day.

## 5. Constraints

- Flutter app in this repo, Android + iOS, phones and tablets; same look,
  structure and patterns as the Quote App
  (`/Applications/Projects/Aanchal_Quote_App`).
- Firebase: anonymous Auth, Cloud Firestore. **No Firebase Storage and no
  Cloud Functions**, so the app runs on the free (Spark) plan.
- **A new, dedicated Firebase project.** Not the Quote App's. This repo's
  `firestore.rules` is therefore the complete rules file for that project.
  The `ATTENDANCE_` collection prefix is kept anyway; it's harmless and
  matches the Quote App's convention (builder's call).
- Firestore document limit is 1 MB, so photos are stored as compressed
  JPEG bytes (about 50 KB, roughly 480 px on the long side) inside documents.
- Writes are not awaited for completion (Quote App pattern). Firestore
  applies them to the local cache at once and syncs later.

## 6. Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **A (chosen)** | On-device: Google ML Kit face detection to find and crop the face, then a MobileFaceNet-style TFLite model to compute an embedding, compared by cosine similarity | Free, under 1 s, **works offline**. Less accurate than the cloud option; the threshold needs tuning on real photos. Adds about 5 MB to the app. |
| B | AWS Rekognition `CompareFaces` through a Firebase Cloud Function | Most accurate and tamper-resistant, but needs internet for every mark, an AWS account and the Firebase Blaze plan |
| — | Azure Face (needs Microsoft approval before use) and Google Cloud Vision (detects faces but can't identify them) | Ruled out |

The user picked **A** because sites often have weak signal.

**Photo storage:** Firestore document bytes (`Blob`), not Firebase Storage.
This avoids the Blaze plan and works offline.

## 7. Users and roles

- Everyone signs in anonymously and enters a name, exactly as in the Quote
  App's `NameScreen`.
- `ATTENDANCE_users/{uid}.role` is `"supervisor"` for everyone in this
  version. The field stays so a `"manager"` role can be added later, set
  from the console as in the Quote App.
- Every supervisor sees **all** sites and all workers.

## 8. Screens and flow

```
Name screen ──► Sites list ──► Register site (name, quotation no., city) ──► back to Sites list
                    │
                    └─► Site (employee list) ──► Add employee (name + camera photo) ──► back to list
                                │
                                └─► Employee: take photo ─► match ─► Mark in / Mark out
```

### 8.1 Sites list (home)
- App bar with an **add** action ("Register site") at the top.
- Each row shows the **site name** in bold with the **quotation number**
  in small text below it. City may also appear in the small line
  (builder's choice).
- Sorted by site name.
- Empty state: an illustration or icon, "No sites yet", and a
  **Register a new site** button.

### 8.2 Register site
- Fields: Site name, Quotation number, Site city. All required.
- **Submit** saves and returns to the Sites list.

### 8.3 Site → Employee list
- Title is the site name. **Add employee** action at the top.
- Each row: worker name plus today's status: *Not marked*, *In 9:42 AM*,
  or *In 9:42 AM · Out 6:05 PM*.
- Empty state: "No employees yet" and an **Add employee** button.

### 8.4 Add employee
- Name field, a **Take photo** button that opens the **camera only**
  (rear camera by default, switching allowed), and a preview.
- The photo must contain **exactly one face**. Otherwise show "No face
  found" or "More than one face" and ask for a retake.
- **Consent checkbox** (required): "Worker has agreed to their photo being
  used for attendance". This covers face data under India's DPDP Act.
- **Submit** (enabled when the name, a valid photo and consent are present) saves
  the worker with their reference photo and face embedding, then returns
  to the Employee list.

### 8.5 Employee (mark attendance)

```
┌──────────────────────────────┐
│ ←  Ramesh Kumar              │
│      [ registered photo ]    │
│                              │
│  Today · 29 Nov 2026         │
│  In: 9:42 AM    Out: —       │
│                              │
│   ✅ Photo matched  6:05 PM   │
│   [      Mark out       ]    │
│   [    Retake photo     ]    │
└──────────────────────────────┘
```

- Shows the registered photo and today's in and out times.
- The next action is decided by today's record:
  - no record → **Mark in**
  - marked in, not out → **Mark out**
  - both done → "Attendance complete for today", with no photo button.
- **Take photo** (camera only) → detect face → embed → compare:
  - **Match:** show "Photo matched" plus the current date and time
    *above* the button, and enable **Mark in** or **Mark out**. Tapping it
    saves the record. The photo is discarded.
  - **Mismatch:** show "User photo does not match", keep the button
    disabled, and save a mismatch record with the photo. **Retake** is
    allowed, and every failed try is recorded.
  - **No face / multiple faces:** show that message and ask for a retake.
    This is *not* recorded as a mismatch.
- A match is valid only for the action it was taken for. If the
  supervisor leaves the screen, they must take a new photo.

## 9. Data model (Firestore)

All names below carry the `ATTENDANCE_` prefix.

| Path | Fields |
|---|---|
| `ATTENDANCE_users/{uid}` | `name`, `role: "supervisor"`, `createdAt` |
| `ATTENDANCE_sites/{siteId}` | `name`, `quotationNumber`, `city`, `createdByUid`, `createdByName`, `createdAt` |
| `ATTENDANCE_employees/{employeeId}` | `siteId`, `name`, `faceEmbedding: List<double>`, `embeddingModel` (model id/version), `consentGiven: true`, `consentAt`, `createdByUid`, `createdByName`, `createdAt` |
| `ATTENDANCE_employeePhotos/{employeeId}` | `photo: Blob` (JPEG). Kept separate so the employee list doesn't download photos. |
| `ATTENDANCE_attendance/{employeeId}_{yyyy-MM-dd}` | `employeeId`, `employeeName`, `siteId`, `siteName`, `date`, `inAt` (device time), `inServerAt` (server time), `inByUid`, `inByName`, `inScore`, and the same `out*` fields once marked out |
| `ATTENDANCE_photoMismatches/{autoId}` | `action: "in" \| "out"`, `employeeId`, `employeeName`, `siteId`, `siteName`, `quotationNumber`, `supervisorUid`, `supervisorName`, `attemptedAt` (device), `serverAt` (server), `score`, `threshold`, `photo: Blob` |

Notes:
- Device time is shown in the UI so it appears at once offline. Server time
  is saved next to it so someone checking in the console can spot a phone
  with its clock changed.
- `{employeeId}_{date}` as the document id enforces one record per worker
  per day.
- `embeddingModel` lets a later model change detect and re-register old
  embeddings.
- The previous self-check-in code (`ATTENDANCE_records`,
  `MyAttendanceScreen`, `TeamAttendanceScreen`) is **removed**. It
  holds no real data.

### Security rules (intent)
- Signed-in users can read everything above except their own role
  changes. Users can create their own `users` doc only with
  `role: "supervisor"` and can't change `role`.
- Sites, employees and employee photos: create by any signed-in user,
  with `createdByUid == auth.uid`. Employees also require
  `consentGiven == true`. No update or delete from the app.
- Attendance: create only without `out*` fields; update only to add
  `out*` fields once; no delete.
- Mismatches: create only, with `supervisorUid == auth.uid`; no update or
  delete.

## 10. Face matching (decided parts)

- Detection: `google_mlkit_face_detection`. Exactly one face is required.
  Crop the face box with a small margin.
- Embedding: a MobileFaceNet-class TFLite model bundled as an asset, run
  with `tflite_flutter`. Input about 112×112, output a 128 or 192-d vector,
  L2-normalised.
- Compare by cosine similarity with a single **threshold constant** in
  code. Match if `score >= threshold`.
- Registration stores one embedding per worker.
- Marking is **1:1**: the new photo is compared only with that worker's own
  saved embedding, never with other workers'.

## 11. Left to the builder

- Exact model file and its source. It must have a licence that allows
  commercial use; record the source in the README.
- Initial threshold value, chosen from a small test with real photos. Make
  it easy to change later.
- Camera package (`image_picker` with `ImageSource.camera`, or `camera`).
- Image downscale and compression settings, within the about-50 KB target.
- Visual details beyond the sketches, following the Quote App's theme.
- Whether city appears in the Sites list row.
- Tests: unit tests for models, date keys, the cosine and threshold
  function, and the next-action logic; widget tests for empty states and
  button enablement with a fake matcher.
