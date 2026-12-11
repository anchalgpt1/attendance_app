# Partial Registration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Managers can register workers with only name and code; supervisors complete or replace a worker's photo from a searchable list; only registered workers can be added to a site.

**Architecture:** A worker without a face embedding is "partly registered". Managers create workers (photo optional); supervisors update only the photo fields of an existing worker. Rules enforce both.

**Tech Stack:** Flutter, cloud_firestore (fake_cloud_firestore in tests), on-device TFLite embeddings.

**Spec:** `docs/superpowers/specs/2026-12-11-partial-registration-design.md`

## Global Constraints

- Copy exactly: "User is already registered", "Re-register", "Register", "Save", "Take photo", "Retake photo", "Already registered: <name> (<code>)", "Search name or code".
- Partly registered = `faceEmbedding` empty; `Employee.isRegistered => faceEmbedding.isNotEmpty`.
- Name normalisation for duplicate checks: trim, collapse inner whitespace, lowercase (as now).
- Registration still needs internet (existing offline / "Could not check code: <code>" handling).
- `flutter analyze` and `flutter test` clean at the end of every task (baseline 164).

## Review Focus

1. A supervisor must never be able to change a worker's name or code — UI fields locked, repository method has no name/code params, rule forbids those keys.
2. Manager registering without a photo must not write a photo doc or `consentAt`, and must still be refused for a used code.
3. A partly registered worker must not appear in Add to site results — even when searched by exact code.
4. Re-register must not be reachable for a partly registered worker, and Register (complete) must not be reachable for a registered one.
5. A photo matching a different worker with the same name is refused in all three photo paths (manager create, supervisor complete, supervisor re-register), but a photo matching the *same* worker on Re-register is allowed.

---

### Task 1: Data and rules

**Files:** Modify `lib/models.dart`, `lib/repository.dart`, `firestore.rules`. Test `test/models_test.dart`, `test/repository_test.dart`.

**Interfaces:**
- `bool get isRegistered` on `Employee`.
- `registerEmployee({by, name, code, List<double>? embedding, String? embeddingModel, Uint8List? photo})` — all three photo params null together = partly registered (`faceEmbedding: []`, `embeddingModel: ''`, `consentGiven: false`, no `consentAt`, no photo doc); non-null = as now. Assert both-or-none.
- `Future<void> setEmployeePhoto({required AppUser by, required Employee employee, required List<double> embedding, required String embeddingModel, required Uint8List photo})` — batch: employee `update` of exactly `faceEmbedding`, `embeddingModel`, `consentGiven: true`, `consentAt`, `updatedAt` (server timestamps), `updatedByUid`, `updatedByName`; photo doc `set`.
- Rules per spec "Rules".

- [ ] Failing tests: partial register writes `faceEmbedding: []`, `consentGiven: false`, no `consentAt`, no photo doc, code doc present, `isRegistered` false; full register unchanged; `setEmployeePhoto` changes only the listed keys (name and code untouched) and writes the photo; `isRegistered` true afterwards.
- [ ] Run — fail. Implement. Rules: no automated test; add a field-by-field cross-check to the report.
- [ ] `flutter analyze && flutter test` — pass. Commit "Allow partly registered workers".

### Task 2: Register user screens

**Files:** Modify `lib/ui/register_user_screen.dart` (manager form: photo optional), create `lib/ui/complete_registration_screen.dart` (supervisor), modify `lib/ui/home_screen.dart` (supervisor's Register user → new screen). Tests `test/register_user_screen_test.dart`, `test/complete_registration_screen_test.dart`, `test/home_screen_test.dart`.

**Interfaces:**
- Manager: `RegisterUserScreen({required AppUser user})` — Register enabled with name + valid code (+ consent only if a photo was taken); duplicate checks as now (photo+name check only when a photo exists).
- Supervisor: `CompleteRegistrationScreen({required AppUser user})` — search (name or code) over `watchAllEmployees`; partly registered pick → locked name/code, Take photo, consent, **Register**; registered pick → red "User is already registered", photo, name, code, **Re-register** → Take photo, consent, **Save**. Both call `setEmployeePhoto`; a photo matching another worker (different id) with the same normalised name is refused. On success pop with snack "Registered <name>" / "Photo updated for <name>".

- [ ] Failing tests: manager registers without photo (partial, no photo doc); manager with photo needs consent; manager used code refused; supervisor home Register user opens the new screen, manager's opens the form; supervisor completes a partial worker (embedding + photo saved, name/code unchanged); registered pick shows the red message and Re-register replaces the photo; no editable name/code fields on the supervisor screen; same-name other-worker photo refused; same worker's own photo on Re-register allowed.
- [ ] Run — fail. Implement. `flutter analyze && flutter test` — pass. Commit "Supervisors complete or replace worker photos".

### Task 3: Site filter and README

**Files:** Modify `lib/ui/site_attendance_screen.dart`, `README.md`. Test `test/site_attendance_screen_test.dart`.

- [ ] Failing test: a partly registered worker is not offered in Add to site, searched by name or by exact code.
- [ ] Implement (filter `isRegistered` in the search results). README: the two states, manager vs supervisor Register user, consent only with a photo, rules must be republished.
- [ ] `flutter analyze && flutter test` — pass. Commit "Only registered workers can be added to a site".
