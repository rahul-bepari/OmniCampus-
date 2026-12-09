<div align="center">

# OmniCampus

**One app for everything a university student needs: classes, results, CGPA, tasks, campus life and community.**

A multi-university student platform built with Flutter and Supabase.

![Release](https://img.shields.io/badge/release-v0.1.0--beta-blue)
![Flutter](https://img.shields.io/badge/Flutter-3.22%2B-02569B?logo=flutter&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-Postgres%20%2B%20RLS-3ECF8E?logo=supabase&logoColor=white)
![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Web-lightgrey)
![Status](https://img.shields.io/badge/status-beta-orange)

[Download](#download) · [Features](#features) · [Architecture](#architecture) · [Limitations](#limitations)

</div>

> [!WARNING]
> OmniCampus is in **beta (v0.1.0)** and is **not production-ready**. See [Limitations](#limitations) before relying on it.

---

## Why OmniCampus?

Student information is usually scattered across portals, PDFs, group chats and notice boards. OmniCampus brings it into one app and keeps each university's data separated at the database level.

The headline feature is **transcript import**: upload your transcript PDF, and the app reads it **on your phone**, shows what it found, and (after you confirm) builds your course list and CGPA. The PDF is never uploaded.

---

## Download

Get the latest Android build from the [**Releases**](../../releases) page and install `app-release.apk`.

> The beta APK is signed with a debug key. Android may ask you to allow installs from this source.

---

## Features

### Transcript import (IUB)
- Pick your transcript PDF from the IUB student portal
- The PDF is parsed **on the device** and is never uploaded; only the parsed rows are stored
- Review sheet shows what was found before anything is saved
- Reads name, student ID, major, semesters, every course with its grade, retakes and printed totals
- Handles wrapped course titles and the `SUMMER` semesters
- Student-owned data: only you can read it, and you can delete it at any time
- Imported data is clearly marked as **unofficial** (`email_match` or `self_reported`)

### CGPA tools
- Follows IUB rules: `W` ignored, `F` counted with 0 points, a retake (`R`) replaces the old grade, transfer (`T`) ignored
- Courses that earn 0 credit are shown as "not counted"
- Cumulative GPA, credits earned and per-semester GPA
- Retake simulator and new-course simulator
- Improvement suggestions

### Academics
| Tab | What it does |
|---|---|
| **Overview** | Summary of your academic status |
| **Timetable** | Official timetable, plus **your own classes** for universities that haven't published sections |
| **Courses** | Your course list |
| **Assignments & Exams** | Deadlines, with "mark submitted" |
| **Results** | Published results only |
| **Attendance** | Verified attendance only |
| **CGPA** | Transcript import and CGPA tools |

### Planner
- Tasks and study plan
- Add tasks and track them

### Campus
- **Directory** of campus contacts
- **Events**
- **Library**
- **Careers**

### Community
- Community feed and study groups
- Create study groups; private (invite-only) groups supported
- Report posts
- **Petitions**: create, view and support student petitions

### AI assistant
- Answers from your university's own knowledge base, with source citations
- Daily usage quota per user
- Falls back to showing the matching passages when no AI provider is configured
- The provider key stays in server secrets and is never sent to the app

### Notifications and profile
- In-app notifications
- Profile and sign-out
- Join a university with a verified email domain

### Admin tools
- Announcements
- Member management (approve, change roles; admins can't edit themselves)
- CSV import for departments and courses
- University settings
- Integrations overview
- Audit log of admin actions

### Security and privacy
- **Per-university data isolation** enforced by Postgres Row Level Security (RLS)
- Students see grades only after they are **published** and attendance only when **verified**
- Memberships are created only through secure server functions, not by the client
- Platform admins have no blanket access to a university's data
- Views run with `security_invoker`, so RLS applies through them

---

## Tech stack

| Layer | Technology |
|---|---|
| App | Flutter, Material 3, Dart |
| State and routing | Riverpod, GoRouter |
| Backend | Supabase: Postgres, Auth, Edge Functions |
| Authorisation | Row Level Security and security-definer RPCs |
| PDF reading | `syncfusion_flutter_pdf` (on-device) |
| File picking | `file_picker` |
| Typography | Inter via `google_fonts` |
| AI function | Deno Edge Function with a configurable provider |

---

## Architecture

```
Flutter app ──(user JWT)──► Supabase Auth + PostgREST ──► Postgres (RLS on every table)
     │                                                        ▲
     └────────► Edge Function: ai-assistant ──────────────────┘
```

- **Tenant** = one university. Every tenant-owned row carries `university_id`.
- The tenant comes from the user's **active membership**; the client never supplies it.
- Triggers reject links between rows of different universities.
- The transcript importer runs fully on the device; the server only validates and stores rows.

More detail: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) · [`docs/TRANSCRIPT_IMPORT.md`](docs/TRANSCRIPT_IMPORT.md) · [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md) · [`docs/DESIGN_RESOLUTIONS.md`](docs/DESIGN_RESOLUTIONS.md)

### Project layout
| Path | Contents |
|---|---|
| `lib/` | Flutter app, organised by feature in `lib/features` |
| `supabase/migrations` | Schema, RLS and RPC functions |
| `supabase/functions` | Edge Functions (AI assistant) |
| `supabase/tests` | Database test suite |
| `messaging/` | Separate delivery database and design notes |
| `test/` | Dart unit tests |
| `docs/` | Architecture, integrations and design decisions |

---

## Testing

As recorded in the project docs:
- 161 database checks and 27 Dart unit tests passed
- CGPA results matched the printed totals of a real IUB transcript, including every semester GPA
- The Dart CGPA engine matched the original TypeScript calculator on 300 random transcripts

---

## Limitations

- **Encrypted messaging is not active yet.** The database layer exists, but there is no encryption adapter.
- No push notifications, payments or offline support
- Transcript data is **student-uploaded and unverified**; there is no registrar verification step yet
- The AI assistant needs its server function deployed and a provider key configured
- University SSO is wired in the client but untested
- No SIS or LMS sync; admins use CSV import instead
- Storage-bucket policies are not implemented (there are no file uploads yet)
- The IUB email domain is assumed to be `iub.edu.bd` (see `supabase/iub_bootstrap.sql`)
- Shared-database multi-tenancy means the service-role key bypasses RLS, so keep it secret

See [`docs/FEATURE_REPORT.md`](docs/FEATURE_REPORT.md) for the full status of each feature.

---

## Roadmap

- [ ] Real IUB course catalog and class schedule
- [ ] Faculty grade entry
- [ ] Registrar verification for imported transcripts
- [ ] Encrypted messaging
- [ ] Push notifications
- [ ] Admin view of transcript statistics

---

## Contributing

Issues and pull requests are welcome. Please open an issue first so the change can be discussed.

---

