# Manager Workflow: Design

Date: 2026-11-29
Project: `/Applications/Projects/attendance_app` (Flutter, Android + iOS, Firebase project `attendance-app-d3a5a`)
Builds on: `2026-11-29-site-attendance-design.md` (supervisor app, already built)

## 1. Intent and why

Managers **pay workers** from the attendance that supervisors record. They
need to see each site's attendance and **download it as Excel** for a date
range, for the whole site or for one worker. Managers only view and
download. They never register sites, add workers or mark attendance.

## 2. Goals

- A user whose `ATTENDANCE_users/{uid}.role` is `"manager"` (set by hand in
  the Firebase console) sees the manager version of the app. The switch is
  live: no reinstall or restart needed.
- Manager **Sites list**: all sites, the same list supervisors see, without
  the Register site action.
- Manager **Employee list** (tap a site): every worker at the site with
  **today's** status (`Present · In 9:42 AM · Out 6:05 PM`, or `Absent`), and
  a **Download attendance** action in the app bar for the whole site.
- Tapping a worker opens the same **Download attendance** page scoped to
  that one worker.
- **Download page**: quick range buttons, a From and To date, a Download
  Excel button. Defaults to **Yesterday**. Dates are limited to the **last 6
  months**, and **today can never be selected**: the latest date is
  yesterday, so every downloaded day is complete (user's decision).
- **Excel format** (identical for site and single worker): one sheet with
  columns, in order: **Employee name | Date | Attendance | In time | Out time**.

## 3. Non-goals

- Failed-match (mismatch) review or export. Later.
- Managers registering sites, adding workers or marking attendance.
- Hours worked or totals columns. Not requested.
- Holiday or weekly-off calendar. Every day is a working day.
- Assigning supervisors or managers to particular sites. Everyone sees all
  sites.
- A durable manager identity. Sign-in stays anonymous, so a manager who
  reinstalls the app or changes phone comes back as a supervisor and must be
  made manager again in the console. The user accepted this for now;
  phone-number sign-in is a later improvement.
- A cloud function or server-generated Excel (needs the Blaze plan).

## 4. Anti-goals

- **A download that silently leaves out attendance.** It is used for pay, so
  a partial or stale file is worse than no file.
- A manager's phone being able to write attendance, workers or sites.
- A worker showing as Absent for days before they were registered.

## 5. Constraints

- Free Spark plan: Firestore + anonymous Auth only, no Cloud Functions.
- Firestore reads are billed and limited on Spark: fetch only the needed rows.
- Same look and patterns as the existing app and the Quote App (Excel export
  in `/Applications/Projects/Aanchal_Quote_App/lib/excel_export.dart` and
  `lib/ui/excel_actions.dart`: `excel` package, Save to Downloads via a
  MediaStore MethodChannel in `MainActivity.kt` on Android, `share_plus`
  share sheet everywhere).

## 6. Approaches

| Decision | Chosen | Rejected and why |
|---|---|---|
| Where the Excel is made | **On the phone** with the `excel` package (the Quote App's approach) | Cloud function: needs the Blaze plan and more setup |
| How attendance is fetched | **Exact query**: `siteId == X` (or `employeeId == X`) and `date` between From and To, backed by two composite indexes | Fetch all of a site's attendance and filter on the phone: reads every record ever saved on each download (about 9,000 reads for 50 workers × 6 months) and can hit Spark daily limits |
| Manager screens | **Reuse** `SitesScreen` and `EmployeesScreen`, switching on role, plus one new `DownloadAttendanceScreen` (controller's call; user didn't object) | Separate manager screens: more code to keep in sync |

## 7. Roles and routing

- `AppUser.role` is already loaded. Add `bool get isManager => role == 'manager'`.
- `main.dart` AuthGate keeps routing to `SitesScreen(user: user)`. The
  screens adapt to `user.isManager`. Because AuthGate streams the user doc,
  changing the role in the console switches the UI live.
- Anything that isn't `"manager"` is treated as a supervisor (current behaviour).

## 8. Screens

### 8.1 Sites list (manager)
Same list and rows as supervisors. **No** Register site action. Empty state
reads `No sites yet` with no button.

### 8.2 Employee list (manager)
- Title: site name. App bar action: **download icon**, tooltip `Download
  attendance`. It opens `DownloadAttendanceScreen` for the whole site.
- No Add employee action, and the empty state has no button
  (`No employees yet`).
- Row: worker name, and below it today's status:
  - record with In and Out → `Present · In 9:42 AM · Out 6:05 PM`
  - record with In only → `Present · In 9:42 AM`
  - no record → `Absent`
- Tapping a row opens `DownloadAttendanceScreen` for that worker. (For a
  supervisor, tapping still opens Mark attendance, unchanged.)

### 8.3 Download attendance page
```
┌──────────────────────────────┐
│ ←  Download attendance       │
│    Lodha Park · All workers  │   (or: Lodha Park · Ramesh Kumar)
│ [Yesterday] [Last 7 days]    │
│ [This month] [Last month]    │
│ From:  28 Nov 2026  📅        │
│ To:    28 Nov 2026  📅        │
│ [   Download Excel   ]       │
└──────────────────────────────┘
```
- Quick ranges (highlight the active one; editing a date clears the highlight):
  - **Yesterday**: yesterday → yesterday (default)
  - **Last 7 days**: the 7 days ending yesterday
  - **This month**: 1st of this month → yesterday. Disabled on the 1st of
    the month, when it would be empty.
  - **Last month**: the 1st → last day of the previous month
- Date pickers allow only dates from **today minus 6 calendar months**
  (`DateTime(y, m - 6, d)`) up to **yesterday**. Today is never selectable. From ≤ To is enforced: picking
  a From after To moves To to the same day, and vice versa.
- Quick ranges are clamped to the 6-month limit. (Only Last month on the
  first days of a month could come close, and it stays inside.)
- **Download Excel**: same flow as the Quote App. On Android a bottom sheet
  offers **Save to Downloads** or **Share**. On iOS it goes straight to
  Share. While building, show a progress indicator and disable the button.
  - Success on Downloads → snack `Saved to Downloads: <file name>`.
  - Failure → snack `Could not download attendance: <error>`.
  - **No rows** (the site has no workers, or a single worker registered
    after To) → snack `No attendance to download for this range`, and no
    file is made, so an empty file can't be mistaken for "nobody worked"
    (controller's call).

## 9. Excel content

- One sheet, named `Attendance`. Bold header row:
  `Employee name | Date | Attendance | In time | Out time`.
- **One row per worker per day**, for each day from
  `max(From, worker's registration date)` to `To`, inclusive.
  Registration date = the local date of `ATTENDANCE_employees.createdAt`
  (read `createdAt` into `Employee`). Every worker this app creates has it;
  if it's somehow missing, include every day in the range (controller's call).
- Attendance:
  - doc with `inAt` → `Present`. In time is `inAt` and Out time is `outAt`,
    or blank if there's no mark-out.
  - no doc → `Absent`, with In and Out blank.
- Formats: Date `01 Nov 2026`; times `9:42 AM` (the app's `formatTime`),
  written as text cells.
- Sort: employee name (case-insensitive), then date ascending.
- Single-worker export: the same columns, that worker's rows only.
- Workers who moved sites are separate worker records (per the first spec),
  so each site's export shows only that site's record.
- File name: `<Site name> attendance <dd-MMM-yyyy> to <dd-MMM-yyyy>.xlsx`, or
  `<Site name> <Worker name> attendance … .xlsx` for one worker. Strip
  characters that aren't allowed in file names.

## 10. Data access

- Site export: `ATTENDANCE_attendance` where `siteId == site.id` and
  `date >= fromKey` and `date <= toKey` (string `yyyy-MM-dd` keys sort
  correctly). Workers: a one-off server get of the site's
  `ATTENDANCE_employees` (new repository method). Not the cached stream,
  so a recently added worker can't be silently left out (controller's call).
- Worker export: `ATTENDANCE_attendance` where `employeeId == e.id` and the
  same date range.
- **Fetch from the server** (`GetOptions(source: Source.server)`) for
  downloads. If offline or the fetch fails, show `Connect to the internet to
  download attendance` and produce no file. This is the anti-goal of a
  silent partial file for pay. (Controller's call.)
- Today's status on the employee list keeps the existing `watchSiteDay`
  (cache is fine for a live view).
- **Composite indexes** (the user is creating them in the console now; also
  commit them as `firestore.indexes.json` for the record):
  1. `ATTENDANCE_attendance`: `siteId` ASC, `date` ASC
  2. `ATTENDANCE_attendance`: `employeeId` ASC, `date` ASC

## 11. Security rules changes

- Add `function isSupervisor()`: `get(.../ATTENDANCE_users/$(request.auth.uid)).data.role == 'supervisor'`.
- Require `isSupervisor()` on **create** for sites, employees,
  employeePhotos, attendance (create and update) and photoMismatches.
- Reads stay `signedIn()`. Managers need to read everything.
- Users: unchanged. A user can create their own doc only with
  `role: 'supervisor'` and can't change their role; managers are made in
  the console.
- The user must **republish** `firestore.rules` after this change.
- Edge: a brand-new user's own doc doesn't exist until the name screen
  saves it. That's fine, because they can't reach any write before that.

## 12. Left to the builder

- Widget structure, styling within the existing theme, chip and button
  styling for the quick ranges.
- Whether to build the workbook in `compute`/an isolate (6 months × a site's
  workers can be a few thousand rows). Builder decides from measured cost.
- Android Save to Downloads: port the Quote App's MethodChannel +
  MediaStore code (Android 10+) and the `WRITE_EXTERNAL_STORAGE` permission
  limited to Android 9 and older.
- Tests: unit tests for range presets (including month boundaries and the
  6-month clamp), the row-filling logic (absent days, registration date,
  in-only), file-name sanitising and the role getter; widget tests for
  manager vs supervisor UI differences and the download page defaults.
