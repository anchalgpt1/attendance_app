# Site worker list and one-to-one photo match — design

Date: 2026-12-09. Changes the marking flow from
`2026-12-05-register-and-mark-flow-design.md`; everything else in that design
stands.

## Why

Searching every registered worker's photo for a match (1:N) is not reliable
enough in practice. Comparing the new photo with one known worker's photo (1:1)
is. So the supervisor picks the worker first, from a per-site list.

## Goals

- **Unchanged:** Register user, register site, the home screen, the manager
  screens and downloads, the three amounts (Refreshments, Daily expense,
  Advance) at Mark Out, the interim Excel layout.
- **Supervisor site screen:**
  - At the top, a searchable dropdown of **all** registered workers, filtered
    as the supervisor types a name or code, and an **Add to site** button.
  - Below it, this site's workers (everyone added to the site), sorted by name,
    each showing name, code and today's status (In / Out time or "Not
    marked"). Tapping a worker opens the mark screen.
  - Workers already on this site are not offered in the dropdown (my call).
- **Mark screen** for the chosen worker: name, code and registered photo;
  today's In/Out; **Take photo**. The photo is compared with **that worker's**
  registered photo only.
  - Match → **Mark In** or **Mark Out** (from today's record, as before).
  - No match → "Photo does not match" and a **Mark by code** option: the
    supervisor types the worker's code; if it equals this worker's current code
    the mark is saved with method `code` (my call: typing the code, not a bare
    button, so a code mark needs the worker's code).
  - Mark Out shows the three amount boxes, same validation as now.
- A worker can be on any number of sites. No removing a worker from a site.

## Non-goals

- Removing workers from a site, or reordering the list.
- Changing what managers see.

## Anti-goals

- Marking a worker without either a photo match against their own photo or
  their code typed in.

## Approaches

1. **Separate site-list records** — chosen. One record per worker per site,
   create-only. Registration and the worker record are untouched; rules stay
   simple.
2. A list of site ids on the worker record — rejected: every Add edits the
   worker record (looser rules, write clashes).

## Design

### Data

New collection `ATTENDANCE_siteWorkers/{siteId}_{employeeId}`:
`siteId`, `employeeId`, `employeeName`, `employeeCode`, `addedByUid`,
`addedByName`, `addedAt`. The site list reads names and codes live from the
employee records (so re-registration changes show); the copies on this record
are for audit.

Failed photo matches are recorded in `ATTENDANCE_photoMismatches` with
`action: 'in'` or `'out'`, the employee, site, score and photo (the shape the
rules already accept).

### Rules

`ATTENDANCE_siteWorkers/{id}`: read signed-in; create only by a supervisor,
id must be `siteId + '_' + employeeId`, `addedByUid == auth.uid`,
`addedAt == request.time`, the employee and site must exist; update and delete
denied. Adding the same worker twice is therefore a no-op the app avoids (and
the rules deny as an update).

### Screens

- `SiteAttendanceScreen` (supervisor): replace **Add user attendance** with the
  dropdown + **Add to site** and the site's worker list. Managers keep today's
  marks list and **Download previous days**.
- `MarkAttendanceScreen`: back to taking the photo on this screen, 1:1 compare
  (`compareFaces`), keep match expiry, midnight and lifecycle handling, the
  "Marked in at <site>" note, the offline-photo notice and the amounts. Add
  **Mark by code** after a failed match.
- Remove `IdentifyWorkerScreen`, "Not the correct user", the `identify`
  mismatch path and `searchFaces` use in marking (registration keeps its
  duplicate-face check).

## Left to the builder

Dropdown widget choice (e.g. `Autocomplete` / `DropdownMenu` with filtering),
empty-state wording, test layout, README update.
