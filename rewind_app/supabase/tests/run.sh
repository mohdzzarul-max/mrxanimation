#!/usr/bin/env bash
# Runs migrations + SQL security/checkout tests on a throwaway local Postgres (test harness stubs Supabase auth/storage).
# Usage: PGHOST=<socket dir> PGPORT=<port> PGUSER=postgres bash supabase/tests/run.sh
set -euo pipefail
cd "$(dirname "$0")/.."
DB=${DB:-rw_test}
psql -q -c "drop database if exists $DB" -c "create database $DB"
for f in tests/00_supabase_stub.sql migrations/*.sql; do psql -v ON_ERROR_STOP=1 -q -d $DB -f "$f" >/dev/null; done
psql -v ON_ERROR_STOP=1 -q -d $DB -f tests/10_security_and_checkout.sql 2>&1 | tee /tmp/rw_sql_test.log | grep -E "FAIL|ERROR|ALL SQL TESTS PASSED"
echo "assertions passed: $(grep -c 'PASS:' /tmp/rw_sql_test.log)"
