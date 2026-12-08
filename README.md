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
