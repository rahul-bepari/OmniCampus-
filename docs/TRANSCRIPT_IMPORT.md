# Transcript import (IUB) — the "main feature"

A student downloads their transcript PDF from the IUB student portal and uploads it. OmniCampus reads it
**on the phone**, shows what it found, and (after the student confirms) saves the course list. From that one file we get
name, student ID, major, every course + grade + semester, retakes, and the CGPA.

## How it works
```
PDF (on device) -> text_rows.dart / pdf_text_extractor.dart -> transcript_parser.dart -> review sheet
                -> RPC import_transcript (validates + stores rows) -> transcript_imports / transcript_entries (owner-only)
```
* `cgpa_engine.dart` — IUB rules: W ignored, F = attempted with 0 points, a retake (R) replaces the old grade, transfer (T) ignored.
  Port of the web calculator; checked against the original TypeScript on 300 random transcripts with zero differences.
* The **PDF is never uploaded**. Only parsed rows go to Supabase.
* Imported data is **student-uploaded, not official**. It lives in its own tables and never feeds `grade_entries` /
  `student_gpa()` ("official results only"). `verification` = `email_match` when the transcript's student ID equals the
  ID in the student's confirmed university e-mail (e.g. 2012345@iub.edu.bd), else `self_reported`.
* Only the student can read their transcript (RLS). University admins cannot. Students can delete it.
* One account per student ID; an account's ID can't be swapped by uploading someone else's transcript.

## Setup
See `START_HERE.md` in the project root: everything (tab, dashboard card, migration) is already wired in.

## What was tested (on a real IUB "Advisor Copy" transcript)
* Parsed: name, ID, major, **minor**, 11 semesters (incl. `SUMMER 1`), 53 course rows, wrapped titles, and the printed totals.
* Calculated **CGPA 2.74, 108 credits earned, 296.10 grade points** = exactly the printed values; all 11 semester GPAs match the
  printed "GPA :" lines (an exact tie like 2.225 prints as 2.22, so ties round half-to-even).
* The same payload the app sends was run through the database: 53 rows stored, `email_match`, department created,
  and the stored rows re-compute to CGPA 2.74. DB suite: 161 checks pass. Dart: 27 unit tests pass.
* Dart engine == the original TypeScript on 300 random transcripts (0 differences).

## What this transcript taught us (all handled)
* `Name:` and `Major(s):` are on the same row -> the name stops before `Major(s):`.
* Long titles wrap onto an extra row ("... Science & / Engineering") -> re-attached to the course.
* `T` rows are attempts that a later `R` (retake) replaced; they are ignored once a retake exists. They are labelled
  "replaced by retake" in the app.
* Some passing grades earn 0 credit (e.g. CSE104 C+): they are shown as "not counted" and excluded, as IUB does.
* "Credits attempted" printed on the transcript (133) counts every row, so the app shows the printed number.

## Still unverified
* **Syncfusion's word boxes.** The row builder was tested with the real PDF's word positions (read with pdfplumber), but the
  `syncfusion_flutter_pdf` package itself has not been run (no Flutter SDK here). If the app says "No courses found",
  tell me and I'll adapt `pdf_text_extractor.dart`.
* **Flutter screens** are not compiled yet: run `flutter analyze` and send me any errors.
* **IUB e-mail domain** is assumed to be `iub.edu.bd` (`supabase/iub_bootstrap.sql`). Change it there if different.
* `test/fixtures/iub_transcript_sample.txt` is built from a real transcript (name, ID and address replaced by dummies, but the
  courses/grades are real). Delete it and the "real IUB transcript fixture" test group before publishing the repo if you
  don't want that public.
* **Syncfusion Community License** (free for individuals/small teams) covers `syncfusion_flutter_pdf`.

## Not built yet
Class schedule, faculty and the real IUB course catalog (no data source yet — admins can import via the existing import tool),
admin view of transcript statistics, a registrar "verified" step.
