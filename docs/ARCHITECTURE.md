# Architecture

**Client**: Flutter (Material 3, custom tokens from `DESIGN.md`), Riverpod, GoRouter. Feature-first folders under `lib/features`.
**Backend**: Supabase (Postgres 15+, Auth, Edge Functions). All authorisation is enforced by Postgres RLS and security-definer RPCs; the client only reads/writes through the user's JWT.
**Messaging**: separate database/service (`messaging/`), no plaintext columns, no private keys. Client crypto sits behind `MessagingCrypto`; the shipped adapter is `UnavailableMessagingCrypto`.

## Tenant isolation
1. Tenant = `universities.id`. Every tenant-owned row carries `university_id`.
2. The tenant is derived from `university_memberships` (status `active`) for `auth.uid()` via `app.is_member / has_role / is_admin`. The client never supplies an authoritative tenant.
3. Memberships have **no client write policy**. They are created only by `claim_membership` (verified email domain, starts `pending` unless the university opts in to auto-verify) and `admin_set_membership` (tenant admin only, cannot edit self, audited).
4. `app.enforce_same_tenant` triggers reject foreign keys that point into another tenant (e.g. section → another university's course).
5. Students see grades only when `published_at` is set; attendance only when `verified`.
6. Platform admins live in `platform_admins` (service role only). They can read universities/audit rows but have **no** blanket access to tenant data.
7. Views use `security_invoker`, so RLS applies through them.

Limitations: shared-database multi-tenancy means a DB superuser/service-role key bypasses RLS—protect it. Storage-bucket policies and backup separation are not yet implemented (no file uploads exist yet).

## AI
`supabase/functions/ai-assistant`: authenticates the user, atomically consumes quota (`consume_ai_quota`), retrieves chunks through `search_knowledge` (tenant + audience-filtered, full-text search; pgvector can be added), calls a provider selected by secrets, stores history, returns citations. Falls back to showing retrieved passages when the provider is missing/unavailable. It has no access to messaging data.

## Design resolutions
See `DESIGN_RESOLUTIONS.md`.
