# Site Worker List and One-to-One Photo Match Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Supervisors add registered workers to a site from a searchable list, then mark each worker by a 1:1 photo match against that worker's own photo, with a Mark-by-code fallback.

**Architecture:** New create-only `ATTENDANCE_siteWorkers/{siteId}_{employeeId}` records hold site membership. The supervisor site screen shows a search-and-add control plus the site's workers; the mark screen takes the photo itself and compares it with the chosen worker only. The 1:N identify flow is removed.

**Tech Stack:** Flutter, cloud_firestore (fake_cloud_firestore in tests), on-device TFLite embeddings.

**Spec:** `docs/superpowers/specs/2026-12-09-site-worker-list-design.md`

## Global Constraints

- Collection name exactly `ATTENDANCE_siteWorkers`, doc id `'${siteId}_${employeeId}'`, fields exactly `siteId`, `employeeId`, `employeeName`, `employeeCode`, `addedByUid`, `addedByName`, `addedAt`.
- Copy exactly: "Add to site", "Search name or code", "Not marked", "Take photo", "Retake photo", "Photo does not match", "Mark by code", "Mark In", "Mark Out", "Code does not match this worker".
- Keep unchanged: Register user, register site, home screen, manager screens and downloads, amount boxes and their validation ("Enter a valid amount"), `matchThreshold` 0.60, `matchLifetime` 2 minutes, `normalizeCode`/`isValidCode`.
- Writes stay un-awaited (offline-first); errors surface via snack, as elsewhere.
- `flutter analyze` and `flutter test` clean at the end of every task (baseline 149 passing).

## Review Focus

1. Adding a worker who is already on the site (double tap, two phones) must not create a second row or an error the user sees — test in Task 1/2.
2. Search must match code case-insensitively and with spaces ("cc 12" finds CC12) — test in Task 2.
3. Mark by code with the wrong code, or another worker's code, must not mark — test in Task 3.
4. A failed photo must not be usable later: Mark In stays disabled until a matching photo or a correct code — test in Task 3.
5. A worker re-registered with a new name/code shows the new values in the site list — test in Task 2.

---

### Task 1: Site worker data and rules

**Files:**
- Modify: `lib/models.dart`, `lib/repository.dart`, `firestore.rules`, `README.md` (data table + rules note)
- Test: `test/repository_test.dart`

**Interfaces:**
- Produces:
  - `class SiteWorker { final String siteId; final String employeeId; final DateTime? addedAt; factory SiteWorker.fromDoc(...) }` in `models.dart`.
  - `Stream<List<SiteWorker>> watchSiteWorkers(String siteId)` — query `siteId ==`.
  - `Future<void> addWorkerToSite({required AppUser by, required Site site, required Employee employee})` — `set` on `siteWorkers/{siteId}_{employeeId}` with the fields above (`addedAt` server timestamp); un-awaited by callers.
  - `Future<void> recordMismatch({required AttendanceAction action, required AppUser by, required Site site, required Employee employee, required DateTime at, required double score, required Uint8List photo})` — `action: 'in'|'out'`, plus `employeeId`, `employeeName`, `siteId`, `siteName`, `quotationNumber`, `supervisorUid`, `supervisorName`, `attemptedAt`, `serverAt`, `score`, `threshold: matchThreshold`, `photo`.
- Rules: `match /ATTENDANCE_siteWorkers/{id}`: read `signedIn()`; create `isSupervisor()` && `id == siteId + '_' + employeeId` && `addedByUid == request.auth.uid` && `addedAt == request.time` && `exists(employee)` && `exists(site)` && `keys().hasOnly([...7 fields])`; update, delete `false`.

- [ ] **Step 1: Failing tests:** `addWorkerToSite` writes doc `sA_e1` with all 7 fields; `watchSiteWorkers('sA')` returns only sA's workers; adding the same worker twice leaves one doc; `recordMismatch(action: markOut, ...)` writes `action: 'out'` with employee and site fields.
- [ ] **Step 2: Run** `flutter test test/repository_test.dart` — fail.
- [ ] **Step 3: Implement** the interfaces and the rules block. Update the README data table (new row) — rules must be republished.
- [ ] **Step 4: Run** `flutter analyze && flutter test` — pass.
- [ ] **Step 5: Commit** `git commit -m "Add site worker records"`

### Task 2: Supervisor site screen — search, add, worker list

**Files:**
- Modify: `lib/ui/site_attendance_screen.dart`
- Test: `test/site_attendance_screen_test.dart`

**Interfaces:**
- Consumes: Task 1 `watchSiteWorkers`, `addWorkerToSite`; existing `watchAllEmployees`, `watchSiteDay`, `normalizeCode`.
- Produces: supervisor view = search field (hint "Search name or code") listing matching registered workers not already on the site (match: name contains query case-insensitively, or `employeeCode` contains `normalizeCode(query)`); picking one and tapping **Add to site** calls `addWorkerToSite` and clears the field. Below: the site's workers, joined live with `watchAllEmployees` (skip ids with no employee), sorted by name, row "Name · CODE · In 9:02 · Out 6:10" or "Name · CODE · Not marked"; tap pushes `MarkAttendanceScreen(user, site, employee)` (Task 3 signature). Manager view unchanged.

- [ ] **Step 1: Failing tests:** typing "rav" shows Ravi; typing "cc 12" shows CC12; a worker already on the site is not offered; Add to site writes the siteWorkers doc and the worker appears in the list with "Not marked"; a worker with today's In shows "In <time>"; re-registered name shows the new name; manager sees no search field.
- [ ] **Step 2: Run** — fail.
- [ ] **Step 3: Implement** (e.g. `Autocomplete<Employee>` or `DropdownMenu` with filter). Until Task 3 lands, tap may push the current `MarkAttendanceScreen` with `method: MarkMethod.photo`, `match: null`.
- [ ] **Step 4: Run** `flutter analyze && flutter test` — pass.
- [ ] **Step 5: Commit** `git commit -m "Add workers to a site from a searchable list"`

### Task 3: Mark screen — 1:1 photo, Mark by code; remove identify flow

**Files:**
- Modify: `lib/ui/mark_attendance_screen.dart`, `lib/ui/site_attendance_screen.dart` (tap target), `lib/repository.dart` (delete `recordIdentifyMismatch` if unused), `README.md` (supervisor flow)
- Delete: `lib/ui/identify_worker_screen.dart`, `test/identify_worker_screen_test.dart`
- Test: `test/mark_attendance_screen_test.dart`

**Interfaces:**
- Consumes: `compareFaces`, `FaceMatcher.instance`, `Camera.instance`, `preparePhoto`, Task 1 `recordMismatch`.
- Produces: `MarkAttendanceScreen({super.key, required AppUser user, required Site site, required Employee employee, DateTime Function() now = DateTime.now})`. Shows registered photo (keep offline-photo notice), name, code, today's In/Out, "Marked in at <site>" note, **Take photo** / **Retake photo**. Photo → `compareFaces` against `employee`: `Matched` → enables **Mark In/Mark Out** (method photo, score; expires after `matchLifetime`); `NotMatched` → "Photo does not match", `recordMismatch`, shows **Mark by code**; `IncompatibleModel` → existing re-register message plus **Mark by code**; NoFace / MultipleFaces keep existing messages. **Mark by code** opens a code field; Mark In/Out enabled when `normalizeCode(input) == employee.employeeCode`, else "Code does not match this worker"; method code, no score. Mark Out keeps the three amount boxes. After a mark, pop to the site screen. Keep midnight and lifecycle handling.

- [ ] **Step 1: Failing tests:** matched photo → Mark In writes `inMethod: 'photo'` and `inScore`; non-matching photo → "Photo does not match", mismatch doc `action: 'in'`, Mark In disabled; Mark by code with correct code (typed lowercase) → `inMethod: 'code'`, no `inScore`; wrong code → "Code does not match this worker", nothing written; another worker's code → same; matched photo after 3 minutes → "Photo expired, please take a new photo", nothing written; Mark Out with amounts still saves them; complete day → "Attendance complete for today".
- [ ] **Step 2: Run** — fail.
- [ ] **Step 3: Implement;** delete the identify screen and its test; site-screen tap pushes the new signature.
- [ ] **Step 4: Run** `flutter analyze && flutter test` — pass.
- [ ] **Step 5: Commit** `git commit -m "Mark by one-to-one photo match with code fallback"`
