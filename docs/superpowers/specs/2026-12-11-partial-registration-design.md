# Partial registration (manager) and photo completion (supervisor) — design

Date: 2026-12-11. Changes Registration from
`2026-12-09-register-duplicate-block-design.md` and Add to site from
`2026-12-09-site-worker-list-design.md`. Marking is unchanged.

## Why

Managers set up workers (name and code) centrally; supervisors on site take the
photo. A worker can therefore exist before their photo does.

## States

- **Registered:** the worker record has a non-empty `faceEmbedding` (and a photo
  doc).
- **Partly registered:** name and code only; `faceEmbedding` is an empty list,
  no photo doc, `consentGiven: false`.

`Employee.isRegistered => faceEmbedding.isNotEmpty`.

## Manager — Register user

The current screen, but the photo is optional:
- Name and code required. With a photo, the consent tick is required and the
  worker is created registered; without a photo the consent tick is hidden and
  the worker is created partly registered.
- Duplicate rules unchanged: the code already used → "Already registered:
  <name> (<code>)"; with a photo, a photo match with a worker of the same
  (normalised) name → refused the same way.
- Internet required, as now.

## Supervisor — Register user

Only managers create workers (user's choice). The supervisor screen is:
- A search box over all workers (name or code, same matching as Add to site).
- **Partly registered worker picked:** shows name and code, locked; Take photo;
  consent tick; **Register**. Saves the photo onto that worker → registered.
- **Registered worker picked:** red **"User is already registered"** at the
  top, then their photo, name and code; at the bottom **Re-register**: Take
  photo, consent tick, **Save**. Replaces the photo; name and code cannot
  change.
- In both, a new photo that matches a *different* worker with the same
  normalised name is refused ("Already registered: <name> (<code>)").
- After saving, return to the home screen with a confirmation snack.

## Site

Add to site offers only registered workers. Marking is unchanged (site lists
only ever contain registered workers).

## Data

- Create (manager): as now; when no photo, `faceEmbedding: []`,
  `embeddingModel: ''`, `consentGiven: false`, no `consentAt`, no photo doc.
- Photo update (supervisor): batch — employee update of `faceEmbedding`,
  `embeddingModel`, `consentGiven: true`, `consentAt`, `updatedAt`,
  `updatedByUid`, `updatedByName`; photo doc set.

## Rules

- Employees create: `canRegister()`; consent required (`consentGiven == true`,
  `consentAt == request.time`) only when `faceEmbedding.size() > 0`; otherwise
  `consentGiven == false`. Other create checks unchanged.
- Employees update: **supervisors only**; affected keys only `faceEmbedding`,
  `embeddingModel`, `consentGiven`, `consentAt`, `updatedAt`, `updatedByUid`,
  `updatedByName`; `faceEmbedding.size() > 0`; `consentGiven == true`;
  `consentAt == updatedAt == request.time`; `updatedByUid == auth.uid`. Name and
  code can no longer change.
- Photo docs: create/update as now (tied to an employee write).

## Non-goals

Supervisors creating workers; managers re-registering; editing name or code.

## Left to the builder

Widget structure (a role switch inside `RegisterUserScreen` or two screens),
search widget reuse, test layout, README.
