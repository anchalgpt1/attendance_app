# Register user and find-by-photo attendance — design

Date: 2026-12-05. Builds on `2026-11-29-site-attendance-design.md` and
`2026-11-29-manager-workflow-design.md`.

## Why

Workers are no longer tied to one site. A supervisor should not have to find a
worker in a site's list before marking them: they take a photo (or type the
worker's code) and the app finds the worker among everyone registered. The day's
small payouts (refreshments, daily expense, advance) are recorded with the
mark-out so they show up alongside attendance.

## Goals

- A home screen after name entry, with two buttons per role:
  - Supervisor: **Register user**, **Mark attendance**.
  - Manager: **Register user**, **View attendance**.
- **Register user** (both roles): name, **CC employee code**, photo, consent
  tick, **Register**. No site.
- **Mark attendance** (supervisor): site list (as today, including registering
  a site) → site screen with **Add user attendance** at the top and below it the
  workers marked at this site today (name, In time, Out time).
- **Add user attendance**: two choices, **Take photo** or **Use employee code**.
  - Photo matches a registered worker → show that worker's registered photo and
    name with **Mark In** / **Mark Out** (chosen from today's record, as today)
    and **Not the correct user** → code entry.
  - Photo matches nobody → code entry.
  - Code found → same confirm screen as a photo match (photo, name, Mark In/Out).
  - Code not found → "User not found, please register the user" and a
    **Register user** button opening the Register user form.
- When the action is **Mark Out**, three amount boxes sit below the mark
  section: **Refreshments**, **Daily expense**, **Advance**. Blank = 0. They are
  saved with the out mark. Mark In has no amounts.
- **View attendance** (manager): site list with a **Download all sites** button
  in the app bar; tapping a site shows the workers marked there today (name,
  In, Out) and a **Download previous days** button.

## Non-goals

- The final Excel layout. The user will define it later; see "Reports" for the
  interim layout.
- An "all workers" list for managers.
- Deleting workers, or a separate edit screen (re-registering is the edit).
- Migrating existing data: no workers use the app yet (confirmed by the user),
  so old-format workers and old app versions need no special handling.
- Changing how managers are made (still by editing `role` in Firestore).

## Anti-goals

- Marking a worker as someone else without the supervisor seeing who was
  matched: every photo match is shown with the registered photo and must be
  confirmed by tapping Mark In/Out.
- Losing the audit trail: code-based marks and rejected/failed photo matches
  must be distinguishable from photo-confirmed marks.
- Two records for one person. Registering someone who is already registered
  updates their existing record instead (see Registration).

## Constraints

- Flutter + Firebase (Firestore, anonymous auth), on-device TFLite face
  embeddings, offline-first writes. Keep this stack.
- Firestore rules are the only server-side enforcement; nothing can be
  deleted, updates are limited to the single mark-out.
- Codes must be unique across all workers.

## Approaches considered

1. **Workers belong to no site; site views and reports come from attendance
   records** — chosen. Matches the requested flow (workers found anywhere by
   photo or code); smallest change.
2. Same, plus an "All workers" manager screen — not needed now (user said so).
3. Workers keep a home site picked at registration — conflicts with the
   requested Register user form (no site).

Consequence of 1: a site's screens and reports list only people **marked at
that site**. "Absent" can no longer be shown for a site, because nothing ties a
worker to it.

## Design

### Data

- `ATTENDANCE_employees/{id}`: add `employeeCode` (string), `updatedAt`,
  `updatedByUid`, `updatedByName`. No `siteId` any more.
- New `ATTENDANCE_employeeCodes/{code}` → `{ employeeId, createdAt }`, written in
  the same batch as the employee. Rule: create only, never update. This is what
  makes codes unique.
- Code normalisation (my call): trim, uppercase, no inner spaces, before saving
  and before lookup. Format otherwise free text.
- `ATTENDANCE_attendance/{employeeId}_{date}`: add `inMethod` / `outMethod`
  (`photo` | `code`). `inScore` / `outScore` are omitted for code marks. Out
  update also writes `refreshments`, `dailyExpense`, `advance` (numbers ≥ 0,
  default 0).
- `ATTENDANCE_photoMismatches`: also used when an add-attendance photo matches
  nobody (`reason: noMatch`, best score, no employee) or the supervisor taps
  **Not the correct user** (`reason: rejected`, the matched employee and
  score). `action` becomes `identify` for these.

### Rules changes

- Employees, employee photos and employee codes: create allowed for supervisors
  **and managers** (`isSupervisor() || isManager()`); must include a non-empty
  `employeeCode` and a matching `employeeCodes/{code}` doc (`existsAfter`).
- Codes doc: create only if it does not exist; `employeeId` must be set;
  never updated. A code a worker stopped using stays reserved to them; code
  lookup only accepts it if it is still that worker's current `employeeCode`.
- Employees and employee photos: update allowed (supervisor or manager) for
  re-registration: only `name`, `employeeCode`, `faceEmbedding`,
  `embeddingModel`, `updated*` (and `photo`); a changed code needs its new
  `employeeCodes` doc in the same batch.
- Attendance create: may include `inMethod`; `inScore` optional.
- Attendance update (mark out): allowed keys grow to the five out fields plus
  `outMethod`, `refreshments`, `dailyExpense`, `advance`; amounts must be
  numbers ≥ 0.
- Mismatches: `action in ['in','out','identify']`.

### Registration

- After the photo is taken, compare it with every registered worker (same
  search as marking). If it matches someone, show their registered photo and
  name: "Already registered as Ravi (CC123). Update their details?" with
  **Update** (saves the new name, code and photo onto the same record, same
  employee id, so attendance history stays together) and **Different person**
  (registers a new record). My call: confirm rather than update silently, so a
  lookalike never overwrites another worker.
- Before saving, check the code against the server (`employeeCodes/{code}`).
  If offline, block with "Connect to the internet to register" (my call: a
  duplicate code would otherwise only fail later on sync). If taken by a different worker, show "Code already used by <name>".
- After Register, return to wherever the form was opened from (home, or the
  "user not found" screen → back to the site screen).

### Finding a worker by photo

- Load all employees (one Firestore listener, cached for offline use).
- Compare the photo with every employee whose `embeddingModel` matches; pick the
  highest cosine score. Match if ≥ `matchThreshold` (0.60, unchanged).
- Show the confirm screen for that one worker. No candidate list.

### Confirm / mark screen

The existing `MarkAttendanceScreen` is reused for the found worker, with
changes: no second photo is needed (the identifying photo is the match, same
2-minute expiry); shows **Not the correct user** when found by photo; shows the
three amount boxes when the action is Mark Out; records the method. If a
worker was marked In at a different site today, Mark Out still updates that
day's record (its site stays the In site) and the screen shows "Marked in at
<site>" (my call). If attendance is complete for the day, it says so.

### Manager screens

- Site screen: today's marks at that site (`watchSiteDay`) + **Download
  previous days** (the existing date-range download screen, site scope).
- **Download all sites**: same date-range screen, all-sites scope (query
  attendance by date range only).
- The per-worker download is dropped from the manager UI with the worker list.

### Reports (interim layout until the user defines the real one)

One row per attendance record in the range: Date, Site, Employee code, Name,
In, In by, In method, Out, Out by, Out method, Refreshments, Daily expense,
Advance ("by" = supervisor name, "method" = photo or code). No Absent rows. Kept in one function so the real layout replaces it in
one place.

## Left to the builder

- Widget structure, file layout, naming, and tests (follow existing patterns in
  `lib/ui` and `test/`).
- Amount input details (numeric keyboard, up to 2 decimals).
- Exact wording of messages not quoted above.
- README updates for the new data fields and flows.
