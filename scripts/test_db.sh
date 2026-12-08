#!/usr/bin/env bash
# Spins up a throwaway local Postgres DB, applies the shim + migrations + seed, runs SQL tests.
# Usage: scripts/test_db.sh   (needs psql; connection via PG* env vars, default: local socket as current user)
set -euo pipefail
cd "$(dirname "$0")/.."
DB=${TEST_DB:-omnicampus_test}
PSQL="psql -v ON_ERROR_STOP=1 -q -X"
dropdb --if-exists "$DB" && createdb "$DB"
$PSQL -d "$DB" -f supabase/tests/00_shim.sql
for f in supabase/migrations/*.sql; do echo "migrate: $f"; $PSQL -d "$DB" -f "$f"; done
$PSQL -d "$DB" -f supabase/seed.sql
for f in supabase/tests/[1-9]*.sql; do echo "test: $f"; $PSQL -d "$DB" -f "$f"; done
# messaging service uses its OWN database
MDB=${TEST_MSG_DB:-omnicampus_msg_test}
dropdb --if-exists "$MDB" && createdb "$MDB"
for f in messaging/migrations/*.sql; do echo "migrate: $f"; $PSQL -d "$MDB" -f "$f"; done
for f in messaging/tests/*.sql; do echo "test: $f"; $PSQL -d "$MDB" -f "$f"; done
echo "ALL DATABASE TESTS PASSED"
