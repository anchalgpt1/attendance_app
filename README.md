# Site Attendance

A Flutter app (Android and iOS) for supervisors to record worker attendance on
construction sites. A supervisor signs in with a name, picks a site, registers
workers once (name, photo, consent), then marks each worker **In** and **Out**
each day by taking a photo. The photo is compared on the phone with the
worker's saved face; a match records the time. Failed matches are kept for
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
| `users/{uid}` | `name`, `role: "supervisor"`, `createdAt` |
| `sites/{siteId}` | `name`, `quotationNumber`, `city`, `createdByUid`, `createdByName`, `createdAt` |
| `employees/{employeeId}` | `siteId`, `name`, `faceEmbedding`, `embeddingModel`, `consentGiven: true`, `consentAt`, `createdByUid`, `createdByName`, `createdAt` |
| `employeePhotos/{employeeId}` | `photo` (JPEG bytes; separate so lists stay light) |
| `attendance/{employeeId}_{yyyy-MM-dd}` | `employeeId`, `employeeName`, `siteId`, `siteName`, `date`, `inAt`, `inServerAt`, `inByUid`, `inByName`, `inScore`, then the same `out*` fields once marked out |
| `photoMismatches/{autoId}` | `action` (`in`/`out`), `employeeId`, `employeeName`, `siteId`, `siteName`, `quotationNumber`, `supervisorUid`, `supervisorName`, `attemptedAt`, `serverAt`, `score`, `threshold`, `photo` |

`inAt`/`outAt` are the phone's clock; `inServerAt`/`outServerAt` are server
time, so a phone with a changed clock can be spotted. The rules allow creating
records and adding the single mark-out; nothing can be edited or deleted from
the app.

## Managers

A manager can look at attendance but cannot register workers or mark anyone
in or out. Only supervisors can write; the security rules enforce this by
checking the `role` on the person's `ATTENDANCE_users` document.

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

- All sites, and each site's workers.
- Every site's workers with today's status (Present · In … · Out …, or
  Absent).
- Reports downloaded as an Excel file (`.xlsx`) for a site, or for one worker,
  over a date range. Open it in Excel or Google Sheets.

**Offline marks:** supervisors should open the app with internet after each
shift. Download after that; otherwise attendance marked offline may show as
Absent.

**Excel columns:** `Employee name`, `Date`, `Attendance` (Present or Absent),
`In time`, `Out time`. There is one row per worker per day in the chosen
range, starting from the later of the chosen From date and the day the
worker was registered (a day with a record is never dropped); absent workers are listed with blank times.

**Date rules for downloads** (these apply to the Excel download only)

- Only the last 6 months can be downloaded.
- Today can never be chosen (the day is not finished yet).
- The default date is yesterday.

## Indexes

Reports for a site or a worker over a date range need two composite indexes
on `ATTENDANCE_attendance`: `siteId` + `date`, and `employeeId` + `date`
(both ascending). They are listed in `firestore.indexes.json`. Create them
either by:

- Console: https://console.firebase.google.com/project/attendance-app-d3a5a/firestore/indexes
  -> **Composite** -> **Create index**, collection `ATTENDANCE_attendance`,
  fields as above (ascending), query scope **Collection**. Wait until each
  shows **Enabled**; or
- CLI: `firebase deploy --only firestore:indexes`.

## Rules update

After the manager change the rules **must be republished**: paste
`firestore.rules` -> Firestore -> Rules -> **Publish**. Until you do, managers
can still write.

## Reviewing failed matches

Firebase console -> Firestore Database -> `ATTENDANCE_photoMismatches`. Each
document has the photo, score, threshold, worker, site and supervisor.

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
workers registered before the change then show "This worker's photo needs to
be registered again" and must be re-registered.

## Before going live

- [ ] **Publish the rules**: paste `firestore.rules` -> Firestore -> Rules ->
      **Publish**.
- [ ] **Republish the rules** after the manager change (see Managers above).
- [ ] **Create the two composite indexes** (see Indexes above).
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
