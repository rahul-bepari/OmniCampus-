# Integrations requiring external credentials or approval
| Integration | Needed to activate | State |
|---|---|---|
| Supabase project | URL + anon key (client), migrations applied | Required |
| University SSO (SAML) | IdP metadata, Supabase SSO provider, set `university_settings.sso_domain` | Client wired, untested |
| AI provider | Edge Function secrets `AI_PROVIDER/AI_API_KEY/AI_MODEL` | Function written, not deployed/tested |
| Push (FCM) | Firebase project, service account, client token registration code | Not implemented (in-app notifications work) |
| SIS/LMS sync | University API credentials + adapter | Not implemented; CSV import for departments/courses works |
| Payments | Provider account + webhook verifying transactions server-side | Not implemented; read-only records only |
| E2EE messaging | Protocol library decision (see `messaging/docs`), secure storage, delivery service deployment | DB layer done; no crypto adapter |
| Maps/transit/IoT/NFC/BLE/Wallet | Provider keys / university systems / issuer credentials | Not implemented |
