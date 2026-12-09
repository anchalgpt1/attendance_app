# Register user: block duplicates instead of updating — design

Date: 2026-12-09. Changes the Registration section of
`2026-12-05-register-and-mark-flow-design.md`.

## Why

On a real phone, re-registering an existing worker created a second worker.
The user wants registration never to edit an existing worker and never to
create a duplicate: an already-registered person gets an error.

## Rule (user's words: "same code or same photo + same name")

Register is refused, with nothing written, when either:

1. **Same code** — `codeOwnerId(code)` (server read, includes codes a worker
   moved off) returns any worker id; or
2. **Same photo and same name** — the new photo matches an existing worker
   (`searchFaces`, threshold unchanged) **and** that worker's name equals the
   typed name, compared after trimming, collapsing inner whitespace and
   lower-casing.

A photo match with a different name does not block.

Error text: "Already registered: <name> (<code>)" (code omitted if the worker
has none; if the owner of a code isn't in the loaded list, "Already
registered: <code>").

## Removed

The "Already registered … Update their details?" dialog, **Update**,
**Different person**, the "Updating <name>" banner, and every
`updateEmployee` call from the app. `Repository.updateEmployee` and its tests
are deleted; the rules are left unchanged.

## Unchanged

Internet required (offline message, "Could not check code: <code>" for other
errors), consent tick, code format validation, the photo / one-face checks.

## Consequence accepted

No in-app way to refresh a worker's photo; such workers use Mark by code.
