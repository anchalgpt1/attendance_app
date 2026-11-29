# Site Attendance with Face Match Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the self check-in app with a supervisor app: sites → workers → mark in/out, unlocked only by an on-device face match, with failed matches recorded.

**Architecture:** Flutter screens talk to one `Repository` (Firestore, writes not awaited so they work offline) and two swappable singletons: `Camera` (camera-only photo) and `FaceMatcher` (ML Kit face detection + MobileFaceNet TFLite embedding). Every singleton is a settable static, so widget tests swap in `FakeFirebaseFirestore`, `FakeCamera` and `FakeFaceMatcher`.

**Tech Stack:** Flutter 3.47 / Dart 3.13, firebase_core ^5, firebase_auth ^7, cloud_firestore ^7, google_mlkit_face_detection ^1.0.3, tflite_flutter ^0.12.1, image_picker ^1.2.4, image ^4.13.1; dev: fake_cloud_firestore ^4.5.0.

**Spec:** `docs/superpowers/specs/2026-11-29-site-attendance-design.md`

## Global Constraints

- Android + iOS, phones and tablets; keep the Quote App theme/patterns already in `lib/main.dart` (name screen, `BrandBackground`, indigo seed `0xFF3949AB`).
- Firebase: anonymous Auth + Firestore only. No Firebase Storage, no Cloud Functions (Spark plan).
- A new, dedicated Firebase project; `firestore.rules` is the complete rules file.
- Collections prefixed `ATTENDANCE_` (`collectionPrefix` constant).
- Photos: camera only, never gallery. Stored as JPEG `Blob` inside Firestore docs, ~50 KB (480 px long side).
- Matched photos are never stored. Mismatched photos are stored in `ATTENDANCE_photoMismatches`.
- One attendance doc per worker per day: id `{employeeId}_{yyyy-MM-dd}`, local-midnight days.
- Writes are fire-and-forget (not awaited) with a `catchError` → snack bar, like the Quote App.
- Device time shown in UI; server time saved alongside (`...ServerAt` / `serverAt`).
- All users have role `"supervisor"`; every supervisor sees all sites and workers.
- UI copy fixed by the spec: `User photo does not match`, `Photo matched`, `Mark in`, `Mark out`, `Retake photo`, `Take photo`, `Attendance complete for today`, `No face found`, `More than one face`, `No sites yet`, `Register a new site`, `No employees yet`, `Add employee`, `Not marked`, `Worker has agreed to their photo being used for attendance`.

## Review Focus

1. **Camera cancelled** (user backs out of the camera): screen stays as it was, no mismatch recorded, no crash. → tests in Task 4 and Task 5.
2. **Whitespace-only text** in site/worker fields: Submit stays disabled; saved values are trimmed. → tests in Task 2 and Task 4.
3. **Yesterday left open** (marked in, never out): today shows `Mark in` for a fresh day; yesterday's doc is untouched. → test in Task 5.
4. **Match consumed after marking / double tap**: after `Mark in` the match is cleared, so `Mark out` needs a new photo and a second tap can't write twice. → test in Task 5.
5. **Embedding from another model** (different length or `embeddingModel`): friendly message, never a crash or a false match. → tests in Task 3 and Task 5.

---

## File Structure

| File | Responsibility |
|---|---|
| `lib/models.dart` (rewrite) | `AppUser`, `Site`, `Employee`, `AttendanceDay`, `AttendanceAction`, `nextAction`, `dateKey`/`parseDateKey` |
| `lib/repository.dart` (rewrite) | All Firestore reads/writes |
| `lib/photo.dart` (new) | `Camera` singleton + `preparePhoto` (orient, downscale, JPEG) |
| `lib/face/face_matcher.dart` (new) | `FaceMatcher` interface, `FaceResult` types, `cosineSimilarity`, `matchThreshold`, `compareFaces` |
| `lib/face/tflite_face_matcher.dart` (new) | Real ML Kit + TFLite implementation |
| `lib/ui/common.dart` (modify) | Keep helpers; add `todayStatus` |
| `lib/ui/sites_screens.dart` (new) | `SitesScreen`, `RegisterSiteScreen` |
| `lib/ui/employee_screens.dart` (rewrite) | `EmployeesScreen`, `AddEmployeeScreen` |
| `lib/ui/mark_attendance_screen.dart` (new) | `MarkAttendanceScreen` |
| `lib/ui/manager_screens.dart` | Delete |
| `lib/main.dart` (modify) | Route signed-in user to `SitesScreen` |
| `test/fakes.dart` (new) | `FakeCamera`, `FakeFaceMatcher`, `pumpApp` helper |
| `firestore.rules`, `README.md` | Rewrite for the new data model |

---

### Task 1: Data layer (models + repository) and removal of the old screens

**Files:**
- Rewrite: `lib/models.dart`, `lib/repository.dart`
- Delete: `lib/ui/manager_screens.dart`, `lib/ui/employee_screens.dart` (recreated in Task 4)
- Create: `lib/ui/sites_screens.dart` (placeholder `SitesScreen` only, filled in Task 2)
- Modify: `lib/main.dart` (routing), `lib/ui/common.dart` (remove `AttendanceTile`, add `todayStatus`), `pubspec.yaml` (dev dep `fake_cloud_firestore: ^4.5.0`)
- Test: `test/models_test.dart`, `test/repository_test.dart` (replace `test/widget_test.dart`)

**Interfaces:**
- Produces (models.dart):
  - `String dateKey(DateTime d)`, `DateTime parseDateKey(String key)` (keep existing)
  - `class AppUser { String uid; String name; String role; factory AppUser.fromDoc(DocumentSnapshot<Map<String,dynamic>>) }`
  - `class Site { String id; String name; String quotationNumber; String city; factory Site.fromDoc(...) }`
  - `class Employee { String id; String siteId; String name; List<double> faceEmbedding; String embeddingModel; factory Employee.fromDoc(...) }`
  - `class AttendanceDay { String id; String employeeId; String date; DateTime? inAt; DateTime? outAt; factory AttendanceDay.fromDoc(...) }`
  - `enum AttendanceAction { markIn, markOut, complete }` and `AttendanceAction nextAction(AttendanceDay? day)`
- Produces (repository.dart), class `Repository(FirebaseFirestore db)` with `static Repository instance = Repository(FirebaseFirestore.instance);` (settable):
  - `Stream<AppUser?> watchUser(String uid)`; `Future<void> createUser(String uid, String name)` (role `"supervisor"`)
  - `Stream<List<Site>> watchSites()`, sorted by name, case-insensitive
  - `String createSite({required AppUser by, required String name, required String quotationNumber, required String city})`, returns the id
  - `Stream<List<Employee>> watchEmployees(String siteId)`, sorted by name, case-insensitive
  - `String createEmployee({required AppUser by, required Site site, required String name, required List<double> embedding, required String embeddingModel, required Uint8List photo})`: one batch writing `ATTENDANCE_employees/{id}` (with `consentGiven: true`, `consentAt`) and `ATTENDANCE_employeePhotos/{id}`
  - `Future<Uint8List?> getEmployeePhoto(String employeeId)`
  - `Stream<AttendanceDay?> watchAttendance(String employeeId, String date)`
  - `Stream<Map<String, AttendanceDay>> watchSiteDay(String siteId, String date)`, keyed by employeeId (two equality filters; no composite index needed)
  - `Future<void> markIn({required AppUser by, required Site site, required Employee employee, required DateTime at, required double score})`: `set` on `{employeeId}_{dateKey(at)}`
  - `Future<void> markOut({...same...})`: `update` adding `outAt`, `outServerAt`, `outByUid`, `outByName`, `outScore`
  - `Future<void> recordMismatch({required AttendanceAction action, required AppUser by, required Site site, required Employee employee, required DateTime at, required double score, required double threshold, required Uint8List photo})`: `action` stored as `"in"`/`"out"`; callers (Task 5) pass `threshold: matchThreshold`
- Produces (common.dart): `String todayStatus(AttendanceDay? day)` → `Not marked` / `In 9:42 AM` / `In 9:42 AM · Out 6:05 PM`

Field names are exactly those in spec §9.

- [ ] **Step 1: Write failing tests**

`test/models_test.dart`:
```dart
test('nextAction', () {
  expect(nextAction(null), AttendanceAction.markIn);
  expect(nextAction(day(inAt: t(9, 42))), AttendanceAction.markOut);
  expect(nextAction(day(inAt: t(9, 42), outAt: t(18, 5))), AttendanceAction.complete);
});
test('todayStatus', () {
  expect(todayStatus(null), 'Not marked');
  expect(todayStatus(day(inAt: t(9, 42))), 'In 9:42 AM');
  expect(todayStatus(day(inAt: t(9, 42), outAt: t(18, 5))), 'In 9:42 AM · Out 6:05 PM');
});
test('dateKey pads', () => expect(dateKey(DateTime(2026, 3, 7, 23, 59)), '2026-03-07'));
```
`test/repository_test.dart` (with `FakeFirebaseFirestore`):
- `createUser` writes `role == 'supervisor'` to `ATTENDANCE_users/{uid}`.
- `watchSites` emits sites sorted `['alpha', 'Beta', 'gamma']` for inputs `Beta, gamma, alpha`.
- `createEmployee` writes both docs; the photo doc's `photo` round-trips through `getEmployeePhoto` byte-for-byte; employee doc has `consentGiven == true`.
- `markIn` at `DateTime(2026,11,29,9,42)` creates doc id `'e1_2026-11-29'` with `siteId`, `employeeName`, `inByName`; then `markOut` adds `outAt` and `watchAttendance('e1','2026-11-29')` emits a day with both times.
- `watchSiteDay('s1','2026-11-29')` includes only that site's and that date's docs.
- `recordMismatch(action: AttendanceAction.markOut, ...)` writes `action == 'out'`, `supervisorName`, `quotationNumber`, `photo`.

- [ ] **Step 2: Run tests, expect failures** — `flutter test test/models_test.dart test/repository_test.dart` → compile errors (missing types).

- [ ] **Step 3: Implement** models, repository and `todayStatus`. Delete the two old screen files and `test/widget_test.dart`. Placeholder `class SitesScreen extends StatelessWidget { const SitesScreen({super.key, required this.user}); final AppUser user; ... }` returning `Scaffold(appBar: AppBar(title: Text('Sites')))`. In `main.dart` replace the `isManager ? ... : ...` branch with `SitesScreen(user: user)` and drop the deleted imports.

- [ ] **Step 4: Verify** — `flutter test` all pass; `flutter analyze` → `No issues found!`

- [ ] **Step 5: Commit** — `git add -A && git commit -m "Replace self check-in data layer with sites/employees/attendance repository"`

---

### Task 2: Sites list and Register site

**Files:**
- Modify: `lib/ui/sites_screens.dart`
- Create: `test/fakes.dart`, `test/sites_screens_test.dart`

**Interfaces:**
- Consumes: `Repository.watchSites`, `Repository.createSite`, `AppUser`, `Site`
- Produces:
  - `SitesScreen({required AppUser user})`, tapping a row pushes `EmployeesScreen(user: user, site: site)` (Task 4; until then push nothing and leave a `// Task 4` hook)
  - `RegisterSiteScreen({required AppUser user})`, pops after submit
  - `test/fakes.dart`: `Future<FakeFirebaseFirestore> pumpApp(WidgetTester t, Widget home)` sets `Repository.instance = Repository(fake)`, pumps `MaterialApp(home: home)` and returns the fake. Later tasks add `FakeCamera` and `FakeFaceMatcher` here.

- [ ] **Step 1: Write failing widget tests** (`test/sites_screens_test.dart`)
- `empty state`: no sites → finds `No sites yet` and a button `Register a new site`.
- `list row`: seed a site `{name: 'Lodha Park', quotationNumber: 'Q-1042', city: 'Mumbai'}` → finds `Lodha Park` and `Q-1042`.
- `app bar add action` (tooltip `Register site`) opens `RegisterSiteScreen`.
- `submit disabled for blanks`: fields `'  '`, `'Q-1'`, `'Pune'` → Submit button `onPressed == null`.
- `submit saves trimmed and returns`: enter `' Lodha Park '`, `'Q-1042'`, `'Mumbai'`, tap Submit → back on `SitesScreen`, `Lodha Park` listed, Firestore doc `name == 'Lodha Park'`, `createdByUid == user.uid`.

- [ ] **Step 2: Run** `flutter test test/sites_screens_test.dart` → FAIL.
- [ ] **Step 3: Implement both screens**, following the Quote App list style (`MaxWidth`, `EmptyState`, rounded cards). Row title is site name (bold); subtitle is `quotationNumber` (small); city may follow as `Q-1042 · Mumbai` (builder's call).
- [ ] **Step 4: Run** `flutter test` → all PASS; `flutter analyze` clean.
- [ ] **Step 5: Commit** — `git commit -am "Add sites list and register site screens"` (add new files first).

---

### Task 3: Photo preparation, camera, and face-match math

**Files:**
- Create: `lib/photo.dart`, `lib/face/face_matcher.dart`
- Modify: `pubspec.yaml` (add `image_picker: ^1.2.4`, `image: ^4.13.1`), `ios/Runner/Info.plist` (`NSCameraUsageDescription` = `Take workers' photos to check attendance.`), `test/fakes.dart`
- Test: `test/photo_test.dart`, `test/face_matcher_test.dart`

**Interfaces:**
- Produces (photo.dart):
  - `abstract class Camera { static Camera instance = ImagePickerCamera(); Future<Uint8List?> takePhoto(); }`. Returns `null` when cancelled.
  - `class ImagePickerCamera implements Camera`: `ImagePicker().pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.rear)` → bytes. **Never** `ImageSource.gallery`.
  - `Future<Uint8List> preparePhoto(Uint8List raw)`: decode, `bakeOrientation`, downscale so the long side is ≤ 480 (never upscale), `encodeJpg(quality: 80)`. Run via `compute`.
- Produces (face/face_matcher.dart):
  - `sealed class FaceResult`; `FaceFound(List<double> embedding)`, `NoFace()`, `MultipleFaces()`
  - `abstract class FaceMatcher { static FaceMatcher instance = TfliteFaceMatcher(); String get modelId; Future<FaceResult> analyze(Uint8List preparedJpeg); }`. Until Task 6 adds `TfliteFaceMatcher`, default to a `throw UnimplementedError` placeholder, and tests always override it.
  - `const double matchThreshold = 0.60;` (initial; tuned in Task 7)
  - `double cosineSimilarity(List<double> a, List<double> b)`, throws `ArgumentError` on length mismatch or empty input
  - `sealed class MatchOutcome`; `Matched(double score)`, `NotMatched(double score)`, `IncompatibleModel()`
  - `MatchOutcome compareFaces({required Employee employee, required List<double> probe, required String modelId})` returns `IncompatibleModel` when `employee.embeddingModel != modelId` or the lengths differ
- Produces (test/fakes.dart): `class FakeCamera implements Camera { final List<Uint8List?> queue; }` and `class FakeFaceMatcher implements FaceMatcher { final List<FaceResult> queue; String modelId = 'fake-v1'; }`

- [ ] **Step 1: Write failing tests**
- `photo_test`: a 2000×1000 PNG → output decodes as JPEG 480×240; a 300×200 image stays 300×200; a 1000×500 JPEG with EXIF orientation 6 → output 240×480; output for a 2000×1000 noise image is < 120 KB.
- `face_matcher_test`: `cosineSimilarity([1,0],[1,0]) == 1`; `([1,0],[0,1]) == 0`; `([1,0],[-1,0]) == -1`; length mismatch throws `ArgumentError`; `compareFaces` → `Matched` at exactly `matchThreshold`, `NotMatched` just below, `IncompatibleModel` for a different `embeddingModel` and for different lengths.
- [ ] **Step 2: Run** `flutter test test/photo_test.dart test/face_matcher_test.dart` → FAIL.
- [ ] **Step 3: Implement** both files and the fakes.
- [ ] **Step 4: Run** `flutter test` → PASS; `flutter analyze` clean.
- [ ] **Step 5: Commit** — `"Add camera, photo preparation and face comparison"`

---

### Task 4: Employees list and Add employee

**Files:**
- Create: `lib/ui/employee_screens.dart`, `test/employee_screens_test.dart`
- Modify: `lib/ui/sites_screens.dart` (row tap → `EmployeesScreen`)

**Interfaces:**
- Consumes: `Repository.watchEmployees`, `watchSiteDay`, `createEmployee`; `Camera.instance`; `FaceMatcher.instance`; `preparePhoto`; `todayStatus`
- Produces:
  - `EmployeesScreen({required AppUser user, required Site site})`, tapping a row pushes `MarkAttendanceScreen(user:, site:, employee:)` (Task 5; leave a hook until then)
  - `AddEmployeeScreen({required AppUser user, required Site site})`

Add employee flow: `Take photo` → `Camera.takePhoto()` → null: no change → `preparePhoto` → `FaceMatcher.analyze` → `NoFace`: show `No face found`; `MultipleFaces`: show `More than one face`; `FaceFound`: show preview and keep the embedding. Submit is enabled only when trimmed name is non-empty, a `FaceFound` photo is held, and the consent checkbox is ticked. Submit calls `createEmployee(..., embeddingModel: FaceMatcher.instance.modelId, photo: prepared)` (not awaited) and pops.

- [ ] **Step 1: Write failing widget tests**
- `empty state`: `No employees yet` and an `Add employee` button; the app bar title is the site name.
- `list shows today status`: seed employees `Ramesh` (attendance doc today with `inAt` 9:42) and `Suresh` (none) → `In 9:42 AM` and `Not marked`.
- `camera cancelled`: `FakeCamera([null])` → tap `Take photo` → no preview, no error text, Submit disabled.
- `no face`: matcher returns `NoFace()` → `No face found`, Submit disabled.
- `multiple faces`: → `More than one face`.
- `submit requires consent`: name `Ramesh`, `FaceFound`, consent unticked → disabled; tick `Worker has agreed to their photo being used for attendance` → enabled.
- `whitespace name`: `'   '` + face + consent → disabled.
- `submit saves`: → back on list showing `Ramesh`; employee doc has `faceEmbedding`, `embeddingModel == 'fake-v1'`, `consentGiven == true`, `siteId`; photo doc exists.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test` → PASS; analyze clean.
- [ ] **Step 5: Commit** — `"Add employee list and add-employee with photo and consent"`

---

### Task 5: Mark attendance screen

**Files:**
- Create: `lib/ui/mark_attendance_screen.dart`, `test/mark_attendance_screen_test.dart`
- Modify: `lib/ui/employee_screens.dart` (row tap → this screen)

**Interfaces:**
- Consumes: `Repository.getEmployeePhoto`, `watchAttendance`, `markIn`, `markOut`, `recordMismatch`; `Camera`; `FaceMatcher`; `preparePhoto`; `compareFaces`; `nextAction`
- Produces: `MarkAttendanceScreen({required AppUser user, required Site site, required Employee employee})`

Behaviour:
- Shows the registered photo, `Today · <formatDate>` and `In: <time or —>    Out: <time or —>`. It watches `watchAttendance(employee.id, dateKey(DateTime.now()))`.
- `nextAction` decides the action. For `complete`, show `Attendance complete for today` and no photo or action buttons.
- Before a photo, the action button (`Mark in` or `Mark out`) is visible but disabled, and `Take photo` is shown.
- After a photo: `Matched` → `Photo matched` plus `formatDate(now)` and `formatTime(now)` above the enabled button, and `Retake photo`. `NotMatched` → `User photo does not match`, button stays disabled, `recordMismatch(...)` is fired with the prepared photo and score. `IncompatibleModel` → `This worker's photo needs to be registered again` with nothing recorded. `NoFace` / `MultipleFaces` → their messages with nothing recorded.
- The match state stores the action it unlocked. It is cleared after the button is tapped, and whenever the streamed `nextAction` no longer equals that action.
- The match uses `DateTime.now()` when the button is tapped as `at`.

- [ ] **Step 1: Write failing widget tests** (seed one site, one employee with embedding `[1,0]`, model `fake-v1`, and a photo doc)
- `mark in on match`: matcher → `FaceFound([1,0])` → `Photo matched` shown, `Mark in` enabled → tap → doc `e1_<today>` has `inAt`, `inScore == 1.0`, and the screen shows `Mark out` **disabled** (match consumed) with `In:` time filled.
- `mark out`: seed today with `inAt` → photo match → `Mark out` → doc has `outAt` → `Attendance complete for today`.
- `mismatch`: matcher → `FaceFound([0,1])` → `User photo does not match`, `Mark in` disabled, exactly one `ATTENDANCE_photoMismatches` doc with `action == 'in'`, `employeeName`, `supervisorName`, `photo`; `Retake photo` → match → `Mark in` enabled; still one mismatch doc.
- `camera cancelled`: `FakeCamera([null])` → no message, no mismatch doc.
- `no face`: → `No face found`, no mismatch doc.
- `incompatible model`: employee `embeddingModel: 'old-v0'` → `This worker's photo needs to be registered again`, no mismatch doc, button disabled.
- `yesterday open`: seed doc for yesterday with `inAt` only → screen shows `Mark in` flow and `In: —`; yesterday doc unchanged after marking in today.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test` → PASS; analyze clean.
- [ ] **Step 5: Commit** — `"Add mark in/out with face match and mismatch recording"`

---

### Task 6: Real face matcher (ML Kit + TFLite) and platform setup

**Files:**
- Create: `lib/face/tflite_face_matcher.dart`, `assets/models/mobilefacenet.tflite`, `assets/models/README.md` (source URL, licence, input/output shape)
- Modify: `pubspec.yaml` (add `google_mlkit_face_detection: ^1.0.3`, `tflite_flutter: ^0.12.1`, asset `assets/models/mobilefacenet.tflite`), `lib/face/face_matcher.dart` (default `instance = TfliteFaceMatcher()`), iOS deployment target in `ios/Runner.xcodeproj/project.pbxproj` and `ios/Podfile` (`platform :ios, '15.5'` or whatever the ML Kit pod requires), `android/app/build.gradle.kts` (raise `minSdk` only if the build demands it)

**Interfaces:**
- Produces: `class TfliteFaceMatcher implements FaceMatcher` with `modelId == 'mobilefacenet-v1'`

Model: a MobileFaceNet-class `.tflite` with a licence that allows commercial use (record it in `assets/models/README.md`). Read input size and output length from the interpreter's tensors at load time; don't hard-code them.

`analyze(preparedJpeg)` algorithm:
```
write bytes to a temp file → FaceDetector(performanceMode: accurate).processImage(InputImage.fromFilePath)
faces.isEmpty → NoFace; faces.length > 1 → MultipleFaces
decode JPEG (already orientation-baked by preparePhoto, so ML Kit boxes match pixels)
crop the face box expanded by 20% each side, clamped to the image → resize to the model input (e.g. 112×112)
pixels → float32 (v - 127.5) / 128, NHWC RGB → interpreter.run → L2-normalise → FaceFound(vector)
```
Load the interpreter and detector lazily once; reuse them.

- [ ] **Step 1: Add the model and deps**; `flutter pub get` succeeds.
- [ ] **Step 2: Implement** `TfliteFaceMatcher`.
- [ ] **Step 3: Verify the builds** — `flutter build apk --debug` → `✓ Built`; `flutter build ios --debug --no-codesign` → `✓ Built`. Fix the minSdk or iOS target only as the errors demand.
- [ ] **Step 4: Verify tests still pass** — `flutter test` (fakes are unaffected); `flutter analyze` clean.
- [ ] **Step 5: Commit** — `"Add on-device face matcher with ML Kit and MobileFaceNet"`

---

### Task 7: Security rules, README, threshold tuning on a device

**Files:**
- Rewrite: `firestore.rules`, `README.md`
- Modify: `lib/face/face_matcher.dart` (`matchThreshold` after tuning)

`firestore.rules` follows spec §9 "Security rules (intent)" exactly:
- users: self-create with `role == 'supervisor'` and a non-empty `name`; self-update without changing `role`.
- sites, employees, employeePhotos: create with `createdByUid == request.auth.uid` (photo doc: any signed-in user, create only); employees also need `consentGiven == true`; no update or delete.
- attendance: create only when the id is `employeeId + '_' + date`, with no `outAt`; update only adding `outAt, outServerAt, outByUid, outByName, outScore` when `outAt` is absent; no delete.
- photoMismatches: create only with `supervisorUid == request.auth.uid`.
- Every read needs a signed-in user.

README covers: what the app does, the Firebase setup for a **new** project (Android `com.app.attendance_app`, iOS `com.app.attendanceApp`, Anonymous auth, Firestore, paste the rules), the collections table from spec §9, where mismatches are viewed (Firebase console → `ATTENDANCE_photoMismatches`), the model source/licence, and how to change `matchThreshold`.

- [ ] **Step 1: Write the rules and README.**
- [ ] **Step 2: Check the rules** in Firebase console → Rules Playground (needs the user's project) for: a supervisor creating their own user doc (allow), a role change (deny), a second create of the same attendance id (deny), a second mark-out (deny), a mismatch with someone else's `supervisorUid` (deny). If the project isn't set up yet, list these checks in the handoff to the user.
- [ ] **Step 3: Tune the threshold on a real phone** (needs the Firebase keys): register 3 or more people, take 5 match photos each, plus cross-person photos in different light, and log scores in debug builds (`debugPrint`). Set `matchThreshold` midway between the lowest same-person score and the highest different-person score. Record the scores and the chosen value in the README. If no device or project is available, keep `0.60` and say so in the handoff.
- [ ] **Step 4: Final verification** — `flutter analyze` → `No issues found!`; `flutter test` → all pass; `flutter build apk --debug` → `✓ Built`.
- [ ] **Step 5: Commit** — `"Add Firestore rules, README and tuned match threshold"`
