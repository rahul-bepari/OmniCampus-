# Design inconsistencies and how they were resolved
| Issue in the export | Resolution |
|---|---|
| Two palettes (`DESIGN.md` prose vs front-matter) | The 12 screens render the front-matter Material tokens (`#0b1326` etc. in all files) → those are the source of truth (`tokens.dart`). |
| Hard-coded dates/terms (Oct 21, Nov 13, "Spring 2025") | All dates/terms come from the database and device clock. |
| Conflicting names/IDs/class year ("Pacific Tech" vs "Pacific Institute", three ID formats, Class of '26/'27) | Single tenant record; ID shown is `university_memberships.student_number`; class year not shown unless provided. |
| "Stanford Academic Engine", Stanford/MIT in picker | Only onboarded tenants are listed; AI label is tenant-neutral. |
| "FERPA Encrypted", SHA-256 label, "FedRAMP", "Institutional End-to-End Encryption", "Biometric matched" | Removed. Security UI states only what is true (messaging is shown as **Not active**). |
| "Continue as guest" | Omitted: conflicts with membership-derived tenancy. |
| Duo / YubiKey second factor | Not offered; delegated to the university IdP via SSO. |
| Pod voice lounge / whiteboard, NFC tap, BLE attendance, transit, occupancy, wallet passes, mobile order | Shown as explicit "Not active" cards with requirements. |
| Advising chat vs official record | Chat is private; official actions use the audited Petitions module. |
