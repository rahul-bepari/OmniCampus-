# START HERE — setting up OmniCampus on a new Windows laptop

You do **not** copy files into an old project. This folder is the **complete, final project** (all earlier fixes and the new
IUB transcript feature are already inside). You just unzip it, open it in VS Code, and run it.

Use **PowerShell** for every command below. Lines starting with `#` are comments, don't type them.

---
## Step 1 — Install the tools (one time)
Install these, in this order, accepting the defaults. Restart PowerShell after the last one.

| Tool | Where to get it | Check it worked |
|---|---|---|
| Git | https://git-scm.com/download/win | `git --version` |
| VS Code | https://code.visualstudio.com | open it, install the extensions **Flutter** and **Dart** |
| Google Chrome | https://www.google.com/chrome | |
| Flutter SDK | https://docs.flutter.dev/get-started/install/windows — unzip to `C:\flutter`, then add `C:\flutter\bin` to your PATH (Windows search: "Edit environment variables" > Path > New) | `flutter --version` |
| Node.js (LTS) | https://nodejs.org | `node --version` |
| Docker Desktop | https://www.docker.com/products/docker-desktop — start it and wait until it says "running" | `docker --version` |

Run `flutter doctor`. You only need Flutter, Chrome and VS Code to be green (Android is optional; skip it).

## Step 2 — Unzip the project to a SHORT folder
Unzip `omnicampus-full.zip` so you get **`C:\dev\omnicampus`**. The file `pubspec.yaml` must sit directly inside it.
(Short path on `C:` avoids the problems we had on the `D:` drive. Keep the folder name `omnicampus`, Step 5 depends on it.)

Open it in VS Code: **File > Open Folder > C:\dev\omnicampus**. Open the terminal inside VS Code (**Terminal > New Terminal**).
All following commands run in that terminal.

## Step 3 — Create the Flutter platform folders and download packages
```powershell
flutter create . --project-name omnicampus --platforms=web,android
Remove-Item test\widget_test.dart -ErrorAction SilentlyContinue
flutter pub get
```
(`flutter create .` adds the `web` and `android` folders. It does not overwrite our code.)

## Step 4 — Start the database (Docker Desktop must be running)
```powershell
npx supabase init          # if it asks questions, answer n. If it says a config already exists, that's fine.
npx supabase start -x studio
```
The first start downloads a lot and takes several minutes. When it finishes it prints a block with **API URL**
(`http://127.0.0.1:54321`) and a key (**anon key** or **Publishable key**). To show it again: `npx supabase status`.
Starting it automatically applies all migrations (including the new transcript tables) and the demo seed data.

## Step 5 — Add the real university: IUB
```powershell
Get-Content supabase\iub_bootstrap.sql -Raw | docker exec -i supabase_db_omnicampus psql -U postgres -d postgres -v ON_ERROR_STOP=1
```
No error text = success. (If it says "No such container", run `docker ps`, find the name that starts with `supabase_db_`, and use it.)
This is safe to run twice.

## Step 6 — Give the app the database address
```powershell
Copy-Item dart_defines.example.json dart_defines.json
notepad dart_defines.json
```
Paste the key from Step 4 in place of `PASTE-THE-ANON-OR-PUBLISHABLE-KEY-...`, keep the URL `http://127.0.0.1:54321`, save.
(`dart_defines.json` is in `.gitignore` — never commit it.)

## Step 7 — Run the app
```powershell
flutter run -d chrome --dart-define-from-file=dart_defines.json
```
To see it like a phone: in Chrome press **F12**, then **Ctrl+Shift+M**.

## Step 8 — Try the transcript feature
1. Choose **IUB** on the first screen.
2. **Create account** with an email ending in **@iub.edu.bd** (locally no real email is sent). Using
   `YOURSTUDENTID@iub.edu.bd` makes the app label your upload "ID matches your university email".
3. Tap **Request** on the membership screen. IUB auto-approves, so you land on the dashboard.
4. Tap **Import your IUB transcript** (or **Academics > CGPA**), pick your transcript PDF, check the summary, **Save**.
5. You get your CGPA, semester GPAs, the retake/new-course simulators and "Improve" suggestions.

The demo university "Pacific Tech" is still there for the other screens (login `maya.chen@pacifictech.example` /
`demo-password-change-me`). Its CGPA tab says transcript import is IUB-only.

## Daily routine
Start: open Docker Desktop, then `npx supabase start -x studio`, then the `flutter run ...` line from Step 7.
Stop: press `q` in the Flutter terminal, then `npx supabase stop`.
Do **not** run `npx supabase db reset` unless you then repeat Step 5 (it wipes the database and re-applies only the demo seed).

## Check that everything is healthy
```powershell
flutter analyze
flutter test test/transcript_test.dart
```
`flutter analyze` may show ~40 harmless "info" deprecation notes. **Errors** are not harmless: copy them to Claude.
The test should end with "All tests passed".

## If something goes wrong
| Problem | What to do |
|---|---|
| `flutter` / `npx` not recognized | Close and reopen PowerShell/VS Code (PATH only updates in new windows). |
| Supabase start fails / hangs | Docker Desktop must be running. Keep `-x studio`. Try again. |
| Login: "Database error querying schema" | Old database. Run `npx supabase db reset`, then repeat Step 5. |
| App stuck on "configuration needed" | `dart_defines.json` missing/incorrect (Step 6) — URL must be `http://127.0.0.1:54321`. |
| "No courses found" after choosing the PDF | Send Claude the exact message + (if you're willing) the PDF. Don't upload a scan/photo, use the original PDF from the portal. |
| Any red error in `flutter analyze` | Paste it to Claude. |

## Push to GitHub (optional)
```powershell
git init
git add .
git commit -m "OmniCampus with IUB transcript import"
```
Then create an empty repo on GitHub and follow the two `git remote add ...` / `git push` lines it shows.
Before making it public: delete `test/fixtures/iub_transcript_sample.txt` (real course list/grades, identity removed) and the
"real IUB transcript fixture" group in `test/transcript_test.dart`.

More detail: `docs/WHAT_WAS_DONE.md` (full history), `docs/TRANSCRIPT_IMPORT.md` (how the transcript feature works).
# OmniCampus
> **New laptop / first time? Read `START_HERE.md`.** History of the work: `docs/WHAT_WAS_DONE.md`.

Multi-university student platform: Flutter client + Supabase (Postgres/RLS) backend + separate encrypted-messaging delivery database.
**Status: foundation + core student/admin features. Not production-ready** — see `docs/FEATURE_REPORT.md`.

## Prerequisites
Flutter ≥ 3.22 (Dart ≥ 3.4), Supabase CLI + Docker (local stack), PostgreSQL client (`psql`) for DB tests.

## Local development
```bash
supabase start                       # local Postgres/Auth
supabase db reset                    # applies supabase/migrations + supabase/seed.sql (DEMO data)
cp dart_defines.example.json dart_defines.json   # fill URL + anon key printed by `supabase status`
flutter pub get
flutter run --dart-define-from-file=dart_defines.json     # add -d chrome for web
```
Demo logins (local only, password `demo-password-change-me`): `maya.chen@pacifictech.example` (student), `daniel.reyes@pacifictech.example` (faculty), `elena.rostova@pacifictech.example` (advisor), `registrar@pacifictech.example` (admin), `nora.hale@northfield.example` (other tenant). Demo tenants are flagged `is_demo` and labelled in the UI. **Never load seed.sql in production.**

## Tests
```bash
scripts/test_db.sh      # real-Postgres tests: migrations, RLS isolation, workflows (needs a local Postgres + createdb rights)
flutter test            # Dart unit tests
```
`scripts/test_db.sh` uses `supabase/tests/00_shim.sql` to emulate Supabase's `auth` schema; it is not used on a real project.

## Configuration
`.env.example` lists every variable (placeholders only). Edge Function: `supabase functions deploy ai-assistant` then `supabase secrets set --env-file .env`.

## Deployment (outline)
Create a Supabase project → `supabase link` → `supabase db push` (migrations only, **not** seed) → onboard a university via service role (insert into `universities`, `university_settings`, first admin membership) → deploy functions → `flutter build web --dart-define-from-file=...` / `flutter build apk|ipa`. Review quotas/pricing of every service before launch. Back up Postgres (point-in-time recovery) and test restores.

## Layout
`lib/` app · `supabase/migrations` schema+RLS+RPC · `supabase/functions` Edge Functions · `messaging/` separate delivery DB + docs · `docs/` architecture, integrations, design decisions.
