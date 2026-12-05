# Register User and Find-by-Photo Attendance Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the site-first worker list with a role-based home screen, site-less worker registration (name, code, photo), find-by-photo/code attendance marking with Out-time amounts, and attendance-based manager views and downloads.

**Architecture:** Workers lose `siteId`; a unique `employeeCodes/{code}` doc enforces codes. Marking identifies the worker first (1:N face search over all workers, or code lookup), then reuses the existing mark screen for the found worker. Site screens and reports are built from attendance records only.

**Tech Stack:** Flutter, cloud_firestore (fake_cloud_firestore in tests), on-device TFLite embeddings, existing xlsx writer.

**Spec:** `docs/superpowers/specs/2026-12-05-register-and-mark-flow-design.md`

## Global Constraints

- All Firestore collections keep the `ATTENDANCE_` prefix (`collectionPrefix`).
- Writes stay un-awaited/offline-first, except registration, which requires a server code check and is blocked offline with "Connect to the internet to register".
- Code normalisation everywhere: `trim()`, remove all whitespace, `toUpperCase()`.
- Face match threshold stays `matchThreshold = 0.60`; match lifetime stays `matchLifetime = 2 minutes`.
- Amounts: blank = 0; non-negative; up to 2 decimals; stored as `double`.
- Field names exactly: `employeeCode`, `inMethod`, `outMethod` (`'photo'`/`'code'`), `refreshments`, `dailyExpense`, `advance`, `updatedAt`, `updatedByUid`, `updatedByName`.
- Copy exactly: "Register user", "Mark attendance", "View attendance", "Add user attendance", "Take photo", "Use employee code", "Not the correct user", "User not found, please register the user", "Refreshments", "Daily expense", "Advance", "Download all sites", "Download previous days", "CC employee code".
- Run `flutter analyze` and `flutter test` clean at the end of every task (baseline: 102 tests pass).

## Review Focus

1. Code typed with lowercase or spaces (" cc 12 ") must find worker `CC12` — test in Task 1.
2. Amount boxes with junk ("abc", "-5", "1.234") must block Mark Out with an inline error, blank must save 0 — test in Task 6.
3. Photo match older than 2 minutes on the confirm screen must not mark; asks for a new photo — test in Task 6.
4. Re-registering with a code that belongs to a *different* worker must be refused with "Code already used by <name>" — test in Task 4.
5. Code path for a worker already complete today must say so and not write — test in Task 6.

---

### Task 1: Models and repository

**Files:**
- Modify: `lib/models.dart`, `lib/repository.dart`
- Test: `test/models_test.dart`, `test/repository_test.dart`

**Interfaces:**
- Produces:
  - `String normalizeCode(String raw)` in `models.dart`.
  - `Employee` gains `final String employeeCode` (default `''` when missing); `siteId` removed.
  - `AttendanceDay` gains `employeeName`, `siteId`, `siteName`, `inByName`, `outByName` (String, `''` default), `inMethod`, `outMethod` (String?, null → treated as `'photo'` by readers), `refreshments`, `dailyExpense`, `advance` (double, default 0).
  - `enum MarkMethod { photo, code }` with `String get value` (`'photo'`/`'code'`).
  - `class Amounts { const Amounts({this.refreshments = 0, this.dailyExpense = 0, this.advance = 0}); }`.
  - Repository:
    - `Stream<List<Employee>> watchAllEmployees()` (sorted by name).
    - `Future<Employee?> findEmployeeByCode(String code, {bool serverOnly = false})` — reads `employeeCodes/{normalizeCode(code)}`, then the employee; returns null if either is missing **or** the employee's current `employeeCode` differs.
    - `({String id, Future<void> saved}) registerEmployee({required AppUser by, required String name, required String code, required List<double> embedding, required String embeddingModel, required Uint8List photo})` — batch: employee doc, photo doc, code doc `{employeeId, createdAt}`.
    - `Future<void> updateEmployee({required AppUser by, required Employee existing, required String name, required String code, required List<double> embedding, required String embeddingModel, required Uint8List photo})` — batch: update employee (name, code, embedding, model, `updated*`), overwrite photo, create code doc if the code changed.
    - `markIn({by, site, employee, at, required MarkMethod method, double? score})` — writes `inMethod`, omits `inScore` when null.
    - `markOut({by, site, employee, at, required MarkMethod method, double? score, required Amounts amounts})` — writes `outMethod`, the three amounts.
    - `Future<void> recordIdentifyMismatch({required AppUser by, required Site site, required String reason, Employee? employee, required double score, required Uint8List photo, required DateTime at})` — `action: 'identify'`, `reason` is `'noMatch'` or `'rejected'`.
    - `Future<List<AttendanceDay>> fetchAllAttendance(String fromKey, String toKey)` (server source, date range only).
  - Removed: `watchEmployees`, `fetchEmployeesForReport`, `fetchEmployeeAttendance`, `createEmployee`.

- [ ] **Step 1: Write failing tests**
  - `normalizeCode(' cc 12 ') == 'CC12'`; `normalizeCode('Ab-3') == 'AB-3'`.
  - `registerEmployee` writes `ATTENDANCE_employees/{id}` with `employeeCode: 'CC12'` and no `siteId`, `ATTENDANCE_employeeCodes/CC12` with `employeeId: id`, and the photo doc.
  - `findEmployeeByCode('cc12')` returns that employee; `findEmployeeByCode('XX')` returns null.
  - After `updateEmployee(... code: 'CC99')`, `findEmployeeByCode('CC99')` returns the same id with the new name, and `findEmployeeByCode('CC12')` returns null (stale code).
  - `markIn(method: MarkMethod.code)` record has `inMethod: 'code'` and no `inScore` key.
  - `markOut(..., amounts: Amounts(refreshments: 50, advance: 200))` record has `refreshments: 50.0, dailyExpense: 0.0, advance: 200.0, outMethod: 'photo'`.
  - `AttendanceDay.fromDoc` on a record without method/amount fields → `inMethod == null`, amounts `0`.
  - `recordIdentifyMismatch(reason: 'noMatch', employee: null, ...)` writes `action: 'identify', reason: 'noMatch'`, empty `employeeId`.
  - `fetchAllAttendance` returns records from two sites inside the range and excludes ones outside it.

- [ ] **Step 2: Run** `flutter test test/models_test.dart test/repository_test.dart` — expect failures (missing symbols).
- [ ] **Step 3: Implement** the interfaces above. Update existing tests that used `siteId` on employees or the removed methods; callers in `lib/ui` that break are fixed in later tasks — keep the build compiling by temporarily adapting them minimally (e.g. pass `method: MarkMethod.photo`, `amounts: const Amounts()`).
- [ ] **Step 4: Run** `flutter analyze && flutter test` — all pass.
- [ ] **Step 5: Commit** `git commit -m "Add employee codes, mark method and amounts to data layer"`

### Task 2: Find the best face match among all workers

**Files:**
- Modify: `lib/face/face_matcher.dart`
- Test: `test/face_matcher_test.dart`

**Interfaces:**
- Produces: `class FaceSearch { const FaceSearch(this.employee, this.score); final Employee? employee; final double score; }` and `FaceSearch searchFaces({required List<Employee> employees, required List<double> probe, required String modelId})` — skips employees whose model or embedding length differ; `employee` is the highest-scoring worker if its score `>= matchThreshold`, else null; `score` is the best score seen (0 if none comparable).

- [ ] **Step 1: Failing tests:** three employees with embeddings `[1,0]`, `[0,1]`, `[0.9,0.1]`; probe `[1,0]` → employee 1, score 1.0. Probe `[-1,0]` → `employee == null`. Employee with `embeddingModel: 'old'` never returned. Empty list → `employee == null, score == 0`.
- [ ] **Step 2: Run** `flutter test test/face_matcher_test.dart` — fail.
- [ ] **Step 3: Implement** `searchFaces` using `compareFaces`.
- [ ] **Step 4: Run** — pass.
- [ ] **Step 5: Commit** `git commit -m "Add 1:N face search"`

### Task 3: Firestore rules

**Files:**
- Modify: `firestore.rules`

**Interfaces:** none (server). Add `function isManager()` (role `'manager'`) and `function canRegister() { return isSupervisor() || isManager(); }`.

- [ ] **Step 1: Edit rules** per spec "Rules changes":
  - `ATTENDANCE_employees` create: `canRegister()`, `createdByUid == auth.uid`, `consentGiven == true`, non-empty `name` and `employeeCode`, `faceEmbedding is list`, timestamps `== request.time`, and `existsAfter(.../ATTENDANCE_employeeCodes/$(request.resource.data.employeeCode))` with that doc's `employeeId == employeeId`.
  - `ATTENDANCE_employees` update: `canRegister()`, `affectedKeys().hasOnly(['name','employeeCode','faceEmbedding','embeddingModel','updatedAt','updatedByUid','updatedByName'])`, `updatedByUid == auth.uid`, `updatedAt == request.time`, same `existsAfter` code check.
  - `ATTENDANCE_employeePhotos`: create and update with `canRegister()`, `photo is bytes`, size `< 300000`.
  - New `ATTENDANCE_employeeCodes/{code}`: read signed-in; create `canRegister()`, `!exists(...)` implicit via create, `isNonEmptyString(employeeId)`, `createdAt == request.time`; update/delete false.
  - Attendance create: unchanged except `inMethod in ['photo','code']` when present.
  - Attendance update: `hasOnly` list adds `outMethod`, `refreshments`, `dailyExpense`, `advance`; `hasAll` adds the same four; each amount `is number && >= 0`; `outMethod in ['photo','code']`.
  - Mismatches: `action in ['in','out','identify']`.
- [ ] **Step 2: Check** the file parses: `npx -y firebase-tools@latest --version` is optional; if the Firebase CLI is unavailable, re-read the diff for balanced braces. Note in the commit that rules must be published from the console.
- [ ] **Step 3: Commit** `git commit -m "Rules: employee codes, re-registration, manager registration, out amounts"`

### Task 4: Register user screen

**Files:**
- Create: `lib/ui/register_user_screen.dart`
- Delete: `AddEmployeeScreen` from `lib/ui/employee_screens.dart`
- Test: `test/register_user_screen_test.dart` (move relevant cases from `employee_screens_test.dart`)

**Interfaces:**
- Consumes: Task 1 `registerEmployee`, `updateEmployee`, `findEmployeeByCode(serverOnly: true)`, `watchAllEmployees`; Task 2 `searchFaces`.
- Produces: `class RegisterUserScreen extends StatefulWidget { const RegisterUserScreen({super.key, required AppUser user, String? initialCode}); }` — pops with the saved `Employee`'s id (`String?`) on success.

Behaviour: fields "Employee name", "CC employee code" (prefilled from `initialCode`), Take/Retake photo, consent tick, **Register** button (enabled when name, code, photo with one face, consent). On Register: server code lookup (offline/FirebaseException `unavailable` → snack "Connect to the internet to register", stay). Code owned by another worker than the one being updated → inline error "Code already used by <name>". After the photo is analysed, `searchFaces` over all workers: on a match show a dialog with their photo/name/code: "Already registered as <name> (<code>). Update their details?" buttons **Update** / **Different person**; Update makes Register call `updateEmployee` on that worker.

- [ ] **Step 1: Failing widget tests** (FakeCamera, FakeFaceMatcher, `pumpApp`):
  - registers new worker: fields filled, Register → employee and code docs exist; screen pops.
  - code `" cc 7 "` saved as `CC7`.
  - photo matches existing "Ravi" (CC1) → dialog text "Already registered as Ravi (CC1). Update their details?"; tap Update, change name to "Ravi K", Register → same doc id, name "Ravi K", no new employee doc.
  - tap Different person → a new employee doc is created.
  - code belongs to another worker → "Code already used by Sunil", nothing written.
  - Register disabled until consent ticked.
- [ ] **Step 2: Run** — fail.
- [ ] **Step 3: Implement.** For offline detection, the server lookup throws; catch `FirebaseException` and generic errors → the offline message.
- [ ] **Step 4: Run** `flutter analyze && flutter test` — pass.
- [ ] **Step 5: Commit** `git commit -m "Add Register user screen with re-registration"`

### Task 5: Home screen and routing

**Files:**
- Create: `lib/ui/home_screen.dart`
- Modify: `lib/main.dart` (AuthGate routes to `HomeScreen(user: user)` instead of `SitesScreen`)
- Test: `test/home_screen_test.dart`

**Interfaces:**
- Consumes: `RegisterUserScreen` (Task 4); `SitesScreen(user:)` (supervisor list, existing; manager variant in Task 7).
- Produces: `class HomeScreen extends StatelessWidget { const HomeScreen({super.key, required AppUser user}); }`.

- [ ] **Step 1: Failing tests:** supervisor sees "Register user" and "Mark attendance"; manager sees "Register user" and "View attendance"; tapping Register user pushes `RegisterUserScreen`; Mark attendance / View attendance pushes `SitesScreen`.
- [ ] **Step 2: Run** — fail.
- [ ] **Step 3: Implement** — two large `FilledButton`s in `MaxWidth`, app bar shows the user's name.
- [ ] **Step 4: Run** — pass.
- [ ] **Step 5: Commit** `git commit -m "Add role-based home screen"`

### Task 6: Supervisor site screen, identify flow, mark screen changes

**Files:**
- Create: `lib/ui/site_attendance_screen.dart` (site screen for both roles), `lib/ui/identify_worker_screen.dart` (choose photo/code, code entry, not-found)
- Modify: `lib/ui/mark_attendance_screen.dart`, `lib/ui/sites_screens.dart` (site tap → `SiteAttendanceScreen`)
- Delete: `EmployeesScreen` and the rest of `lib/ui/employee_screens.dart`; its tests
- Test: `test/site_attendance_screen_test.dart`, `test/identify_worker_screen_test.dart`, `test/mark_attendance_screen_test.dart`

**Interfaces:**
- Consumes: Task 1 repository; Task 2 `searchFaces`; Task 4 `RegisterUserScreen`.
- Produces:
  - `SiteAttendanceScreen({required AppUser user, required Site site, DateTime Function() now = DateTime.now})` — today's records via `watchSiteDay`, rows "Name · In 9:02 · Out 6:10". Supervisor: **Add user attendance** at top. Manager: **Download previous days** (wired in Task 7).
  - `IdentifyWorkerScreen({required AppUser user, required Site site})` — **Take photo** / **Use employee code**. Photo: analyse, `searchFaces` over `watchAllEmployees` (first value) → match: push `MarkAttendanceScreen(match: PhotoMatch(...))`; no match: `recordIdentifyMismatch(reason: 'noMatch')`, show code entry with message "No match found. Enter the employee code." Code entry: `findEmployeeByCode` (cache ok) → found: push `MarkAttendanceScreen(method: MarkMethod.code)`; not found: text "User not found, please register the user" + **Register user** button → `RegisterUserScreen(initialCode: code)`.
  - `MarkAttendanceScreen({required user, required site, required employee, required MarkMethod method, PhotoMatch? match, now})` where `class PhotoMatch { final double score; final DateTime at; final Uint8List photo; }`. No "Take photo" on this screen. Shows the registered photo, name, code, today's In/Out, and, if `day.siteId != site.id` and not complete, "Marked in at <siteName>". Buttons: **Mark In/Mark Out** and, when `match != null`, **Not the correct user** (records `reason: 'rejected'` with the employee and score, then pops to the identify screen with code entry open). When the action is Mark Out: three `TextField`s **Refreshments**, **Daily expense**, **Advance** (number keyboard). On mark: pop back to the site screen.

- [ ] **Step 1: Failing tests:**
  - Site screen lists only today's records for this site; supervisor sees "Add user attendance"; manager doesn't.
  - Identify by photo match → mark screen shows the matched worker's name; Mark In writes `inMethod: 'photo'`, `inScore`.
  - No photo match → mismatch doc `reason: 'noMatch'`, code entry visible.
  - Code `cc5` for worker CC5 → mark screen; Mark In writes `inMethod: 'code'`, no `inScore`.
  - Unknown code → "User not found, please register the user" and a "Register user" button that opens `RegisterUserScreen` with the code prefilled.
  - Not the correct user → mismatch `reason: 'rejected'`, back on code entry, nothing marked.
  - Review Focus 2: on Mark Out, entering `abc` / `-5` / `1.234` in Advance shows "Enter a valid amount" and Mark Out does nothing; blank fields save `0.0`; `50` / `12.5` save as numbers.
  - Review Focus 3: photo match, advance fake clock 3 minutes, tap Mark In → snack "Photo expired, please take a new photo", nothing written, screen pops to identify.
  - Review Focus 5: worker complete today via code → "Attendance complete for today", no mark button.
  - Marked In at site A, opened from site B → "Marked in at Site A"; Mark Out updates the existing record.
- [ ] **Step 2: Run** — fail.
- [ ] **Step 3: Implement.** Keep the existing midnight and lifecycle handling (match cleared when app is paused; new day → pop with "New day started").
- [ ] **Step 4: Run** `flutter analyze && flutter test` — pass.
- [ ] **Step 5: Commit** `git commit -m "Find workers by photo or code and record out amounts"`

### Task 7: Manager views and interim report

**Files:**
- Modify: `lib/ui/sites_screens.dart` (manager: **Download all sites** action in the app bar; no Register site), `lib/ui/download_attendance_screen.dart` (`site` becomes nullable = all sites; `employee` removed), `lib/ui/site_attendance_screen.dart` (manager **Download previous days**), `lib/report/attendance_report.dart`
- Test: `test/attendance_report_test.dart`, `test/download_attendance_screen_test.dart`, `test/sites_screens_test.dart`

**Interfaces:**
- Consumes: Task 1 `fetchSiteAttendance`, `fetchAllAttendance`, `watchAllEmployees` (one read of `.first`, mapped to `{id: employeeCode}` for the code column).
- Produces:
  - `AttendanceRow({required DateTime date, required String siteName, required String employeeCode, required String employeeName, DateTime? inAt, String inBy, String inMethod, DateTime? outAt, String outBy, String outMethod, double refreshments, double dailyExpense, double advance})`.
  - `List<AttendanceRow> buildAttendanceRows({required List<AttendanceDay> records, required Map<String, String> codesByEmployeeId})` — one row per record, sorted by date, then site name, then employee name (case-insensitive); missing method → `'photo'`; missing out → blank out columns.
  - `attendanceHeader = ['Date','Site','Employee code','Employee name','In time','In by','In method','Out time','Out by','Out method','Refreshments','Daily expense','Advance']`.
  - `attendanceFileName({String? siteName, required DateTime from, required DateTime to})` — `'All sites attendance <from> to <to>.xlsx'` when `siteName` is null.
  - `DownloadAttendanceScreen({super.key, Site? site, DateTime Function() now})`.

- [ ] **Step 1: Failing tests:**
  - `buildAttendanceRows` with two records (one code-marked with amounts, one legacy without method) → header order above, method `'code'` / `'photo'`, amounts as numbers, sorted by date.
  - No "Absent" rows for workers without records.
  - `attendanceFileName(siteName: null, ...)` starts with `All sites attendance`.
  - Manager sites screen shows "Download all sites" and no Register site; tapping it opens the download screen with `site == null`, which fetches via `fetchAllAttendance`.
  - Manager site screen shows "Download previous days", which opens the download screen for that site.
- [ ] **Step 2: Run** — fail.
- [ ] **Step 3: Implement.** Keep the existing date presets, save/share sheet and errors.
- [ ] **Step 4: Run** `flutter analyze && flutter test` — pass.
- [ ] **Step 5: Commit** `git commit -m "Manager attendance views and all-sites download"`

### Task 8: README

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Update** the data table (employees without `siteId`, `employeeCode`, `updated*`; new `employeeCodes`; attendance `inMethod`/`outMethod`/amounts; mismatch `identify` with `reason`), the supervisor and manager flows, and a note that `firestore.rules` must be republished.
- [ ] **Step 2: Run** `flutter analyze && flutter test` — pass.
- [ ] **Step 3: Commit** `git commit -m "Document register and find-by-photo flows"`
