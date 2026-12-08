#!/usr/bin/env bash
# Applies the migration to a throwaway local Postgres and checks the RLS rules.
# Usage: supabase/tests/run_rls_tests.sh   (needs initdb/pg_ctl/psql on PATH)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dir="$(mktemp -d)"
trap 'pg_ctl -D "$dir/data" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$dir"' EXIT
initdb -D "$dir/data" -U postgres >/dev/null
pg_ctl -D "$dir/data" -o "-k $dir -p 54329 -c listen_addresses=''" -w start >/dev/null
psql=(psql -h "$dir" -p 54329 -U postgres -v ON_ERROR_STOP=1 -q -t -A -o /dev/null postgres)
"${psql[@]}" -f "$here/auth_stub.sql"
"${psql[@]}" -f "$here/../migrations/"*_family_sharing.sql
"${psql[@]}" -f "$here/rls_test.sql"
echo "--- dead man's switch"
"${psql[@]}" -f "$here/../migrations/"*_dead_mans_switch.sql
"${psql[@]}" -f "$here/dead_mans_switch_test.sql"
