# What was done, from beginning to end

## 1. The project
OmniCampus: a multi-university student platform. Flutter app (Material 3, dark-first, indigo + emerald, Inter font, GoRouter,
Riverpod) on a Supabase backend (Postgres + Row Level Security + Auth). Built from a Stitch design export. Multi-tenant:
every row belongs to a university and RLS keeps universities apart. Roles: student, faculty, university admin, platform admin.
Messaging is specified as Signal-style end-to-end encrypted and lives in a separate service; it is shown as "Not active" until a
vetted crypto library is chosen.

## 2. First delivery (Nov 1–2)
~56 files: the Flutter app (auth, university select/join, dashboard, academics tabs, planner, notifications, AI assistant UI,
campus, community, petitions, profile, admin screens), 4 SQL migrations (tenancy, academics, features, RLS + RPCs),
`seed.sql` (fictional demo universities Pacific Tech and Northfield), an AI Edge Function (untested), the separate messaging
database + tests, docs. 126 SQL checks passed in a sandbox Postgres. Flutter code could not be compiled by Claude.

## 3. Fixes made on your PC after the first run (now included in this project)
* `flutter analyze` errors: `CardTheme` -> `CardThemeData` (theme.dart); removed `const` on the DropdownMenuItem list
  (profile_screen.dart); `ref.refresh` -> `ref.read` (dashboard_screen.dart).
* `env.dart` now accepts the local `http://127.0.0.1` / `localhost` Supabase URL.
* `OmniCard` uses `IntrinsicHeight` when it has an accent bar (the lists were rendering blank).
* `seed.sql` fixed: real Supabase Auth needs non-NULL token columns, timestamps and app metadata on `auth.users`, otherwise
  login failed with "Database error querying schema". (The test shim was given the same columns.)
* Local run: `npx supabase start -x studio` (the Studio container was unhealthy). App confirmed working in Chrome device mode.
* Android phone run failed with Gradle/Kotlin cache errors (project on D:, pub cache on C:). Dropped for now; the fix to try
  later is keeping the project on C: (`C:\dev\omnicampus`), which this guide already does.

## 4. The new main feature: IUB transcript import (Nov 24–25)
Goal from your teacher: students upload the transcript PDF from the IUB student portal and the app gets their data from it.
* Decision: the PDF is parsed **on the phone** (privacy: it contains name, ID and grades). Only extracted course rows are sent.
* Your TypeScript calculator (`iub-cgpa-calculator`) was ported to Dart: parser, CGPA rules (W ignored, F counts as 0 points,
  a retake replaces the old grade, theory+lab pairs), retake simulator, add-a-course simulator, top-5 improvement suggestions.
  Checked against your TypeScript on 300 random transcripts: 0 differences.
* Found a bug in the web calculator: its "add a new course" preview never changed the CGPA. The Dart version fixes it.
* Database: `transcript_imports` / `transcript_entries` (only the owner can read; even admins cannot), RPCs `import_transcript`
  (validates everything, one account per student ID, an account's ID can't be swapped, auto-creates the department from the
  major, audits) and `delete_my_transcript`. Imported data is "student-uploaded, unverified" and never feeds official grades.
  `iub_bootstrap.sql` creates the real IUB university (assumed email domain `iub.edu.bd`).
* Screens: CGPA tab in Academics, dashboard prompt card, a "check what we found" sheet before saving, privacy explanation.
* Your real transcript then taught us: name and major share a row; `SUMMER 1` terms; long titles wrap onto a second row; Minor;
  `T` = an attempt replaced by a later retake; some passing grades earn 0 credit; printed "credits attempted" counts every row.
  All handled. Result on your transcript: CGPA 2.74, 108 credits, 296.10 points = exactly the printed values, and all 11
  semester GPAs match (exact ties like 2.225 round to even, as the transcript does).

## 5. What is tested and what is not
Tested (sandbox): 161 SQL checks incl. an end-to-end import of a real transcript's data; 27 Dart unit tests; the transcript
logic on your real PDF's word positions.
**Not tested yet:** the Flutter screens (never compiled by Claude) and the `syncfusion_flutter_pdf` package reading a real PDF
inside the app. First thing to do on the new laptop: `flutter analyze`, then upload your transcript and report what you see.

## 6. Not built yet
Class schedule / faculty / full IUB course catalog (a transcript can't provide them), E2EE messaging client, push
notifications, faculty grade-entry UI, community comments/moderation UI, platform-admin console, offline cache, app-level
tests, registrar "verified" step for transcripts.
