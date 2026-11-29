# Manager Workflow Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Users with role `manager` get a view-and-download app: all sites, per-site employee lists with today's Present/Absent status, and an Excel attendance download for a whole site or one worker over a chosen past date range.

**Architecture:**
- Pure Dart report code (`lib/report/`) handles date presets, row filling, the file name and a minimal `.xlsx` writer built on `archive`.
- The `Repository` gains server-only range fetches, backed by two composite indexes.
- An `ExcelSaver` singleton (Android: MediaStore channel ported from the Quote App; everywhere: share sheet) hands the file to the user.
- The existing screens switch on `AppUser.isManager`.

**Tech Stack:** Flutter 3.47 / Dart 3.13, cloud_firestore ^7, archive ^4 (already a transitive dependency via `image`), share_plus ^13.3.1, path_provider ^2.1.6. The `excel` package is **not** used: it pins archive ^3, which conflicts with `image` ^4.13.

**Spec:** `docs/superpowers/specs/2026-11-29-manager-workflow-design.md`

## Global Constraints

- **Manager rule:** a manager is `ATTENDANCE_users/{uid}.role == 'manager'`. Any other role is a supervisor. Managers can't register sites, add workers or mark attendance.
- **Excel layout:** one sheet named `Attendance`, with a bold header `Employee name | Date | Attendance | In time | Out time`.
  - Date format: `01 Nov 2026`.
  - Time format: the existing `formatTime` (`9:42 AM`). Blank when there is no time.
  - Attendance is `Present` or `Absent`.
- **Rows:** one row per worker per day, from `max(From, registration date)` to `To`, inclusive. Sorted by employee name (case-insensitive), then date.
- **Present / Absent:** a doc with `inAt` is `Present`, with Out left blank if there's no `outAt`. No doc means `Absent`.
- **Date limits:** dates are selectable from `earliest = today − 6 calendar months` (day clamped to the month length) through **yesterday**. Today is never selectable. The default preset is **Yesterday**.
- **Presets:**
  - Yesterday
  - Last 7 days: the 7 days ending yesterday
  - This month: the 1st to yesterday. Disabled on the 1st of the month.
  - Last month: the whole previous month
  - Each preset is clamped to `earliest`.
- **Server-only fetches:** downloads fetch employees and attendance with `Source.server`. If the fetch fails or the phone is offline, show `Connect to the internet to download attendance` and make no file.
- **No empty files:** if there are no rows, show `No attendance to download for this range` and make no file.
- **File name:** `<Site> attendance <dd-MMM-yyyy> to <dd-MMM-yyyy>.xlsx`, or `<Site> <Worker> attendance …xlsx` for one worker. Remove the characters `\ / : * ? " < > |`.
- **Manager status line on the employee list:**
  - `Present · In 9:42 AM · Out 6:05 PM`
  - `Present · In 9:42 AM`
  - `Absent`
- **UI copy:** tooltip `Download attendance`; title `Download attendance`; buttons `Yesterday`, `Last 7 days`, `This month`, `Last month`, `Download Excel`.
  - Android sheet: `Save to Downloads` and `Share`.
  - Success snack: `Saved to Downloads: <name>`.
  - Failure snack: `Could not download attendance: <error>`.
- **Security rules:** creates (and the attendance update) require the caller's own user doc to have `role == 'supervisor'`. Reads stay `signedIn()`. After the change, the user must republish the rules and create the two indexes.

## Review Focus

1. **The 31st of a month, and month boundaries.** `earliest` for 31 Aug is 28 Feb, not 3 Mar. Last month on 1 Mar runs from 1 Feb to 28 Feb. This month is disabled on the 1st. → Task 1 tests.
2. **A worker registered mid-range** has no `Absent` rows before their registration date. A worker registered after `To` has no rows at all. → Task 1 tests.
3. **Mark-in without mark-out** gives `Present` with the Out time blank. → Task 1 test.
4. **Names containing `&`, `<`, `"` or `'`** are XML-escaped, so the file still opens. → Task 1 test.
5. **Offline or failed fetch** shows the message and saves nothing. → Task 4 test.

---

## File Structure

| File | Responsibility |
|---|---|
| `lib/report/date_ranges.dart` (new) | Presets, the earliest and latest selectable dates, `DayRange` |
| `lib/report/xlsx_writer.dart` (new) | Minimal one-sheet `.xlsx` bytes from string cells |
| `lib/report/attendance_report.dart` (new) | `AttendanceRow`, `buildAttendanceRows`, `buildAttendanceXlsx`, `attendanceFileName` |
| `lib/report/excel_saver.dart` (new) | `ExcelSaver` singleton (Downloads channel + share) |
| `lib/ui/download_attendance_screen.dart` (new) | Date-range page + download flow |
| `lib/models.dart` | `Employee.createdAt`, `AppUser.isManager` |
| `lib/repository.dart` | Server range fetches |
| `lib/ui/common.dart` | `formatDayMonthYear`, `managerStatus` |
| `lib/ui/sites_screens.dart`, `lib/ui/employee_screens.dart` | Role-aware UI |
| `android/app/src/main/kotlin/com/app/attendance_app/MainActivity.kt`, `AndroidManifest.xml` | Downloads channel |
| `firestore.indexes.json` (new), `firestore.rules`, `README.md` | Indexes, role rules, docs |

---

### Task 1: Report logic (date presets, rows, xlsx writer, file name)

**Files:**
- Create: `lib/report/date_ranges.dart`, `lib/report/xlsx_writer.dart`, `lib/report/attendance_report.dart`
- Modify: `lib/models.dart` (add `final DateTime? createdAt` to `Employee`, parsed from the `createdAt` Timestamp, optional in the constructor), `lib/ui/common.dart` (add `String formatDayMonthYear(DateTime d)` → `01 Nov 2026`), `pubspec.yaml` (add `archive: ^4.0.0` explicitly; match what `image` resolves)
- Test: `test/date_ranges_test.dart`, `test/attendance_report_test.dart`, `test/xlsx_writer_test.dart`

**Interfaces (Produces):**
- `class DayRange { const DayRange(this.from, this.to); final DateTime from, to; }`. Both are date-only (local midnight). Implement `==` and `hashCode`.
- `enum RangePreset { yesterday, last7Days, thisMonth, lastMonth }`
- `DateTime earliestSelectable(DateTime today)`, `DateTime latestSelectable(DateTime today)` (yesterday)
- `DayRange? presetRange(RangePreset p, DateTime today)`. Returns null for `thisMonth` on the 1st. Clamped to `earliestSelectable`.
- `Uint8List buildXlsx({required String sheetName, required List<String> header, required List<List<String>> rows})`. The header row is bold (style index 1). Cells are inline strings (`t="inlineStr"`). The zip holds `[Content_Types].xml`, `_rels/.rels`, `xl/workbook.xml`, `xl/_rels/workbook.xml.rels`, `xl/styles.xml` and `xl/worksheets/sheet1.xml`. All text is XML-escaped.
- `class AttendanceRow { final String employeeName; final DateTime date; final bool present; final DateTime? inAt; final DateTime? outAt; }`
- `List<AttendanceRow> buildAttendanceRows({required List<Employee> employees, required List<AttendanceDay> records, required DateTime from, required DateTime to})`
- `Uint8List buildAttendanceXlsx(List<AttendanceRow> rows)`. Sheet `Attendance`, with the header and formats from Global Constraints.
- `String attendanceFileName({required String siteName, String? employeeName, required DateTime from, required DateTime to})`

- [ ] **Step 1: Write failing tests**
  - `date_ranges_test` (today = 29 Nov 2026 unless noted):
    - `yesterday` → 28 Nov–28 Nov.
    - `last7Days` → 22 Nov–28 Nov.
    - `thisMonth` → 1 Nov–28 Nov.
    - `lastMonth` → 1 Oct–31 Oct.
    - Today 1 Dec 2026: `thisMonth` is null, and `lastMonth` → 1 Nov–30 Nov.
    - Today 1 Mar 2026: `lastMonth` → 1 Feb–28 Feb.
    - `earliestSelectable(31 Aug 2026)` == 28 Feb 2026.
    - `earliestSelectable(29 Nov 2026)` == 29 May 2026.
    - `latestSelectable(1 Jan 2027)` == 31 Dec 2026.
    - Preset clamp: with `earliestSelectable` artificially after the preset's start, `from` is clamped. Use a helper `clampRange(DayRange, earliest)` if needed and test it.
  - `attendance_report_test`:
    - Two employees, `Zoe` and `amit`, sorted as `amit` then `Zoe`.
    - Range 1–3 Nov. `amit` has a doc for 2 Nov with in 9:42 and out 18:05, which gives rows `[Absent, Present 9:42 AM/6:05 PM, Absent]`.
    - An in-only doc gives `present == true` and `outAt == null`.
    - An employee with `createdAt` 2 Nov 15:00 has no 1 Nov row.
    - An employee with `createdAt` after `to` has no rows.
    - An employee with null `createdAt` gets every day.
    - Records for other employees are ignored.
    - `attendanceFileName(siteName: 'Lodha/Park', from: 1 Nov, to: 28 Nov)` == `LodhaPark attendance 01-Nov-2026 to 28-Nov-2026.xlsx`.
    - With `employeeName: 'Ramesh'` → `… Ramesh attendance …`.
  - `xlsx_writer_test`:
    - Decode the bytes with `ZipDecoder`. All 6 entries exist.
    - `sheet1.xml` has the header cells with `s="1"`, plus 1 header row and N data rows.
    - A cell `A & <B> "C" 'D'` appears escaped as `A &amp; &lt;B&gt; &quot;C&quot; &apos;D&apos;`.
    - `workbook.xml` names the sheet `Attendance` when called via `buildAttendanceXlsx`.
    - The header text order matches Global Constraints exactly.
- [ ] **Step 2: Run** `flutter test test/date_ranges_test.dart test/attendance_report_test.dart test/xlsx_writer_test.dart` → FAIL (missing files).
- [ ] **Step 3: Implement.** Cell refs use A–E plus the row number. Add a column width hint (`<cols>`) so the names are readable (builder's call on the widths).
- [ ] **Step 4: Run** the full `flutter test` → PASS. Run `flutter analyze` → clean. Also write a sample file to the scratch area and open it with `unzip -t` to confirm the zip is valid. Report that the user should open one in Excel or Google Sheets during manual testing.
- [ ] **Step 5: Commit** — `"Add attendance report logic and minimal xlsx writer"`

---

### Task 2: Repository range fetches and indexes

**Files:**
- Modify: `lib/repository.dart`
- Create: `firestore.indexes.json`
- Test: `test/repository_test.dart` (extend)

**Interfaces:**
- Consumes: `Employee` (with `createdAt`), `AttendanceDay` (Task 1 / existing)
- Produces:
  - `Future<List<Employee>> fetchEmployeesForReport(String siteId)`: `where('siteId', isEqualTo:)`, `get(const GetOptions(source: Source.server))`, sorted by name (case-insensitive).
  - `Future<List<AttendanceDay>> fetchSiteAttendance(String siteId, String fromKey, String toKey)`: `siteId ==` and `date >= fromKey` and `date <= toKey`, server source.
  - `Future<List<AttendanceDay>> fetchEmployeeAttendance(String employeeId, String fromKey, String toKey)`: the same, filtered on `employeeId`.
  - `firestore.indexes.json` in standard Firebase CLI format, with the composite indexes `ATTENDANCE_attendance (siteId ASC, date ASC)` and `ATTENDANCE_attendance (employeeId ASC, date ASC)`, `queryScope: COLLECTION`.

- [ ] **Step 1: Write failing tests** (FakeFirebaseFirestore; seed attendance docs for 31 Oct, 1 Nov, 15 Nov, 30 Nov and 1 Dec, plus another site and another employee):
  - `fetchSiteAttendance('s1','2026-11-01','2026-11-30')` returns exactly the 1, 15 and 30 Nov docs for s1.
  - `fetchEmployeeAttendance('e1', …)` returns only e1's docs in range.
  - `fetchEmployeesForReport('s1')` returns the s1 employees sorted, with `createdAt` parsed.
  - If the fake ignores `GetOptions`, note that in the report. The server-source call must still be in the code.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** full `flutter test` + `flutter analyze` → clean.
- [ ] **Step 5: Commit** — `"Add server-side attendance range fetches and Firestore indexes"`

---

### Task 3: ExcelSaver (Save to Downloads + share)

**Files:**
- Create: `lib/report/excel_saver.dart`
- Modify: `android/app/src/main/kotlin/com/app/attendance_app/MainActivity.kt`, `android/app/src/main/AndroidManifest.xml` (`WRITE_EXTERNAL_STORAGE` with `android:maxSdkVersion="28"`), `pubspec.yaml` (`share_plus: ^13.3.1`, `path_provider: ^2.1.6`), `test/fakes.dart`
- Reference (read only): `/Applications/Projects/Aanchal_Quote_App/android/app/src/main/kotlin/com/app/sitequote/MainActivity.kt`, `/Applications/Projects/Aanchal_Quote_App/lib/excel_export.dart` (lines ~150–200), and the Quote App's AndroidManifest permission entry.

**Interfaces (Produces):**
- `abstract class ExcelSaver { static ExcelSaver instance = PlatformExcelSaver(); bool get canSaveToDownloads; Future<String> saveToDownloads(String fileName, Uint8List bytes); Future<void> share(String fileName, Uint8List bytes, {Rect? origin}); }`
- `PlatformExcelSaver`:
  - `canSaveToDownloads == Platform.isAndroid`.
  - Downloads goes through `MethodChannel('attendance/downloads')` with method `saveToDownloads`, args `{name, bytes, mime}`. It returns the saved display name.
  - `share` writes to `getTemporaryDirectory()` and calls `SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: xlsx)], sharePositionOrigin: origin))`.
- MIME type: `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`.
- `test/fakes.dart`: `class FakeExcelSaver implements ExcelSaver` records the saved and shared `(name, bytes)`, has a settable `canSaveToDownloads`, and can be set to throw.

- [ ] **Step 1: Port** the Quote App's MainActivity channel into this app's MainActivity. Use package `com.app.attendance_app` and channel `attendance/downloads`. Keep the MediaStore path (Android 10+) and the legacy permission path (Android 9 and older).
- [ ] **Step 2: Implement** `excel_saver.dart` and the fake.
- [ ] **Step 3: Verify** — `flutter analyze` is clean, the full `flutter test` passes, and `flutter build apk --debug` gives `✓ Built`.
- [ ] **Step 4: Commit** — `"Add Excel save-to-Downloads and share"`

---

### Task 4: Download attendance screen

**Files:**
- Create: `lib/ui/download_attendance_screen.dart`, `test/download_attendance_screen_test.dart`

**Interfaces:**
- Consumes:
  - Task 1: `presetRange`, `earliestSelectable`, `latestSelectable`, `buildAttendanceRows`, `buildAttendanceXlsx`, `attendanceFileName`, `formatDayMonthYear`.
  - Task 2: `fetchEmployeesForReport`, `fetchSiteAttendance`, `fetchEmployeeAttendance`.
  - Task 3: `ExcelSaver.instance`.
- Produces: `DownloadAttendanceScreen({required Site site, Employee? employee, DateTime Function() now = DateTime.now})`. If `employee` is null, it covers the whole site.

Behaviour:
- Subtitle is `<site> · All workers`, or `<site> · <worker>`.
- Preset buttons: the selected one is highlighted. `This month` is disabled when `presetRange` returns null. Editing a date clears the highlight.
- From/To rows open `showDatePicker(firstDate: earliest, lastDate: latest)`. A From after To moves To to the same day, and vice versa.
- `Download Excel` does the following:
  1. On Android, a bottom sheet offers `Save to Downloads` or `Share`. If it's dismissed, nothing happens.
  2. Busy state: a spinner, and the button is disabled.
  3. Fetch with a server source. Site downloads use `fetchEmployeesForReport` + `fetchSiteAttendance`. Worker downloads use `[employee]` + `fetchEmployeeAttendance`.
  4. Any fetch exception → snack `Connect to the internet to download attendance`, no file.
  5. Build the rows. If there are none → snack `No attendance to download for this range`, no file.
  6. Build the xlsx and call the saver. Downloads success → `Saved to Downloads: <name>`. A saver exception → `Could not download attendance: <error>`.
- Use a captured `ScaffoldMessenger` and check `mounted` after every await.

- [ ] **Step 1: Write failing widget tests** (`now` fixed at 29 Nov 2026 10:00; FakeFirebaseFirestore seeded; `FakeExcelSaver`):
  - Defaults: the `Yesterday` button is selected, and From and To both show `28 Nov 2026`.
  - Tapping `Last month` shows From `01 Oct 2026` and To `31 Oct 2026`.
  - With `now` = 1 Dec 2026, `This month` is disabled.
  - Site download via Share (`canSaveToDownloads=false`): the saver gets the file name `Lodha Park attendance 28-Nov-2026 to 28-Nov-2026.xlsx`, and the bytes decode (ZipDecoder) to a sheet with the header plus one row per worker.
  - Android path (`canSaveToDownloads=true`): choose `Save to Downloads`, then the snack `Saved to Downloads: …` appears.
  - Worker download: the rows are only for that worker, and the file name includes the worker's name.
  - No workers → `No attendance to download for this range`, and the saver is not called.
  - A fetch failure (a Repository subclass whose fetch throws) → `Connect to the internet to download attendance`, and the saver is not called.
  - Double-invoking `Download Excel` calls the saver once.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** full `flutter test` + `flutter analyze` → clean.
- [ ] **Step 5: Commit** — `"Add download attendance screen"`

---

### Task 5: Role-aware sites and employee screens

**Files:**
- Modify: `lib/models.dart` (`bool get isManager => role == 'manager';`), `lib/ui/common.dart` (`String managerStatus(AttendanceDay? day)`), `lib/ui/sites_screens.dart`, `lib/ui/employee_screens.dart`
- Test: `test/models_test.dart`, `test/sites_screens_test.dart`, `test/employee_screens_test.dart` (extend)

**Interfaces:**
- Consumes: `DownloadAttendanceScreen` (Task 4)
- Produces: role behaviour per spec §8. Supervisor behaviour stays exactly as it is now.

- [ ] **Step 1: Write failing tests**
  - `isManager` is true only for `'manager'`.
  - `managerStatus` gives the three strings from Global Constraints.
  - Manager on `SitesScreen`: no `Register site` tooltip, and the empty state has no `Register a new site` button. Site rows are still listed and still open `EmployeesScreen`.
  - Manager on `EmployeesScreen`: no `Add employee` tooltip or button, and there is a `Download attendance` tooltip that opens `DownloadAttendanceScreen` with subtitle `… · All workers`.
  - Manager rows show `Present · In 9:42 AM · Out 6:05 PM`, `Present · In 9:42 AM` or `Absent`. Tapping a row opens `DownloadAttendanceScreen` for that worker, **not** `MarkAttendanceScreen`.
  - The supervisor tests still pass unchanged.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** full `flutter test` + `flutter analyze` → clean.
- [ ] **Step 5: Commit** — `"Add manager view to sites and employee screens"`

---

### Task 6: Role-based security rules, README, final verification

**Files:**
- Modify: `firestore.rules`, `README.md`

- Rules: add `function isSupervisor() { return signedIn() && get(/databases/$(database)/documents/ATTENDANCE_users/$(request.auth.uid)).data.role == 'supervisor'; }`. Replace `signedIn()` with `isSupervisor()` in the `create` rules for sites, employees, employeePhotos, attendance and photoMismatches, and in the attendance `update` rule. Leave the reads and the users rules unchanged.
- README:
  - A **Managers** section: how to make someone a manager (console → `ATTENDANCE_users` → `role` = `manager`), what managers can do, and the Excel format.
  - The **indexes**: console steps for the two composite indexes, and that `firestore.indexes.json` holds them.
  - Note that the rules must be **republished** after this change.
  - Add these items to "Before going live": create the indexes; republish the rules; open a downloaded file in Excel or Google Sheets.

- [ ] **Step 1: Edit** the rules and README. Desk-check every repository write against the new rules, as a table in the report. Also check that a manager's reads (sites, employees, site-day, range queries) are allowed.
- [ ] **Step 2: Final verification** — `flutter analyze` is clean, the full `flutter test` passes, and `flutter build apk --debug` and `flutter build apk --release` both give `✓ Built`.
- [ ] **Step 3: Commit** — `"Restrict writes to supervisors and document the manager workflow"`
