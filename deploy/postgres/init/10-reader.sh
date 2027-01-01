#!/bin/sh
# The read-only login pitwall_reader, for the MCP server and ask_sql (as pitwall-mcp's
# sql/read_only_role.sql, with the password from PITWALL_READER_PASSWORD).
#
# Postgres runs this once, on the first start with an empty data volume. It is safe to run
# again, for a volume that already has data (the old stack in pitwall-ingest used the same
# volume name) or after changing the password:
#   docker compose exec db sh /docker-entrypoint-initdb.d/10-reader.sh
#
# Postgres sources this file when it is not executable (a Windows checkout drops the bit),
# so it sets no shell options and never exits: it only runs psql, which stops at the first
# error (ON_ERROR_STOP), and a missing password stops the first start with a message.

: "${PITWALL_READER_PASSWORD:?PITWALL_READER_PASSWORD is not set}"

psql -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-pitwall}" --dbname "${POSTGRES_DB:-pitwall}" \
  -v reader_password="$PITWALL_READER_PASSWORD" <<'SQL'
SELECT format('CREATE ROLE pitwall_reader LOGIN PASSWORD %L', :'reader_password')
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'pitwall_reader') \gexec
SELECT format('ALTER ROLE pitwall_reader LOGIN PASSWORD %L', :'reader_password') \gexec

SELECT format('GRANT CONNECT ON DATABASE %I TO pitwall_reader', current_database()) \gexec
GRANT USAGE ON SCHEMA public TO pitwall_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO pitwall_reader;
-- Tables that migrations (and restores) add later are readable too: they are created by
-- this same owner role, whose default privileges these are.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO pitwall_reader;

ALTER ROLE pitwall_reader SET default_transaction_read_only = on;
ALTER ROLE pitwall_reader SET statement_timeout = '10s';
SQL
echo "pitwall_reader: ready (read-only)"
