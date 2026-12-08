# Messaging Phase A: threat model & protocol evaluation (draft)
**Security goals**: server cannot read content; local history encrypted at rest; minimal metadata; honest UI.
**Server can observe**: sender/recipient user and device ids, conversation ids, ciphertext size, timing, IPs. It cannot observe content or private keys. Metadata is NOT hidden.
**Retention**: queued envelopes max 14 days default, hard cap 30, deleted on ack; `msg.purge_expired()` job.
**Candidates** (verify before adopting): community Dart port of Signal protocol (GPL-3.0); FFI wrapper over Signal's libsignal (AGPL-3.0, third-party maintainer); MLS via OpenMLS + flutter_rust_bridge for groups. SenderKey groups lack strong post-compromise security; MLS offers it.
**Blocking decisions**: (1) copyleft licence acceptability, (2) library provenance/maintenance review, (3) web client scope, (4) institutional record-keeping rules for advising.
**Not claimed**: Signal equivalence, audits, FERPA compliance.
**Device storage plan**: SQLCipher DB, key in Android Keystore / iOS Keychain; web unsupported until reviewed.
**Tests done**: DB-level only (`messaging/tests`). Protocol-level tests (server cannot decrypt, tamper detection, removed-member exclusion) cannot exist until an adapter is integrated.
