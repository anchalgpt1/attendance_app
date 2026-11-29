# Site Attendance

A Flutter app (Android and iOS) for supervisors to record worker attendance on
construction sites. A supervisor signs in with a name, picks a site, registers
workers once (name, photo, consent), then marks each worker **In** and **Out**
each day by taking a photo. The photo is compared on the phone with the
worker's saved face; a match records the time. Failed matches are kept for
audit. Marking works offline and syncs when the phone is back online.

## Firebase setup (new project)

1. Create a Firebase project (this app uses `attendance-app-d3a5a`).
2. Add an **Android** app with package `com.app.attendance_app` and an **iOS**
   app with bundle id `com.app.attendanceApp`. Run `flutterfire configure`
   to regenerate `lib/firebase_options.dart`, and place
   `google-services.json` / `GoogleService-Info.plist` as usual.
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

## Before going live

- [ ] **Publish the rules**: paste `firestore.rules` -> Firestore -> Rules ->
      **Publish**.
- [ ] **Rules Playground checks** (Rules tab -> Rules Playground):
  - a supervisor creating their own `ATTENDANCE_users/{uid}` doc with
    `role: "supervisor"` -> allow
  - changing that doc's `role` -> deny
  - a second create of the same attendance id -> deny
  - a second mark-out on the same attendance doc -> deny
  - a `photoMismatches` create with someone else's `supervisorUid` -> deny
- [ ] **Tune the threshold on a real phone**: register 3 or more people, take
      5 match photos of each, plus photos of other people in different light.
      Log the scores in a debug build (`debugPrint`). Set `matchThreshold`
      midway between the lowest same-person score and the highest
      different-person score, then record the scores and chosen value here.
- [ ] **Check an iOS release build on a device**: `flutter build ios --release`
      and test registering and marking on the phone.

## Development

```
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```
