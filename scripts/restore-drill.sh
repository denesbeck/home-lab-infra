#!/bin/bash
# Restore drill: load the newest Immich and Keycloak dumps into throwaway databases,
# compare per-table row counts with the live databases, then drop the copies.
# --keep-immich leaves immich_drill in place for a real restore (see README).
# IMMICH_DUMP=/path or KC_DUMP=/path picks an older dump.
set -Eeuo pipefail

IMMICH_DB=immich_drill
KC_DB=keycloak_drill
KEEP_IMMICH=false
[ "${1:-}" = "--keep-immich" ] && KEEP_IMMICH=true

log() { echo "$(date -u '+%H:%M:%S') $*"; }

cleanup() {
    if [ "$KEEP_IMMICH" = true ] && [ "$FINISHED" = true ]; then
        log "kept $IMMICH_DB for a restore"
    else
        docker exec immich-db dropdb -U postgres --if-exists "$IMMICH_DB" || true
    fi
    docker exec keycloak-db dropdb -U keycloak --if-exists "$KC_DB" || true
    log "drill databases dropped"
}
FINISHED=false
trap cleanup EXIT

COUNTS_SQL="select table_schema||'.'||table_name, (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', table_schema, table_name), false, true, '')))[1]::text
from information_schema.tables
where table_schema not in ('pg_catalog','information_schema') and table_type = 'BASE TABLE'
order by 1"

compare() {
    local container=$1 user=$2 live=$3 drill=$4
    if diff <(docker exec "$container" psql -U "$user" -d "$live" -Atc "$COUNTS_SQL") \
            <(docker exec "$container" psql -U "$user" -d "$drill" -Atc "$COUNTS_SQL"); then
        log "$live: every table's row count matches"
    else
        log "$live: counts differ (< live, > restored dump)"
    fi
    log "$live tables: $(docker exec "$container" psql -U "$user" -d "$drill" -Atc "select count(*) from information_schema.tables where table_schema not in ('pg_catalog','information_schema') and table_type = 'BASE TABLE'")"
}

# Immich: newest pg_dumpall, only the immich database's own section
IMMICH_DUMP=${IMMICH_DUMP:-$(find /mnt/backups/immich-db -maxdepth 1 -name 'immich-db_*.sql.gz' | sort | tail -n 1)}
log "Immich dump: $IMMICH_DUMP ($(stat -c %s "$IMMICH_DUMP") bytes)"
gzip -t "$IMMICH_DUMP"

FILTERED=$(mktemp)
trap 'rm -f "$FILTERED"; cleanup' EXIT
gzip -dc "$IMMICH_DUMP" | awk '
    /^-- Database "immich" dump/ { db = 1 }
    db && /^\\connect immich$/ { body = 1; next }
    body && /^-- PostgreSQL database dump complete/ { exit }
    body && /^\\(restrict|unrestrict) / { next }
    body { sub(/^ALTER DATABASE immich SET /, "ALTER DATABASE immich_drill SET "); print }
' > "$FILTERED"

if grep -nE '^\\connect|DROP DATABASE|CREATE DATABASE|(CREATE|DROP|ALTER) ROLE|ALTER DATABASE immich ' "$FILTERED"; then
    log "ABORT: the filtered Immich dump still has cluster-level statements"
    exit 1
fi
log "filtered Immich section: $(wc -l < "$FILTERED") lines, no cluster-level statements"

docker exec immich-db dropdb -U postgres --if-exists "$IMMICH_DB"
docker exec immich-db createdb -U postgres "$IMMICH_DB"
log "restoring into $IMMICH_DB"
START=$(date +%s)
docker exec -i immich-db psql -U postgres -d "$IMMICH_DB" -v ON_ERROR_STOP=1 -q < "$FILTERED" > /dev/null
log "Immich restore took $(( $(date +%s) - START )) s"
compare immich-db postgres immich "$IMMICH_DB"
docker exec immich-db psql -U postgres -d "$IMMICH_DB" -At \
    -c "select 'assets '||count(*) filter (where \"deletedAt\" is null)||' active, '||count(*) filter (where \"deletedAt\" is not null)||' trashed' from asset" \
    -c "select 'users '||count(*)||', linked to Keycloak '||count(*) filter (where \"oauthId\" <> '') from \"user\"" \
    -c "select 'people '||count(*) from person" \
    -c "select 'albums '||count(*) from album" \
    -c "select 'smart_search '||count(*) from smart_search"

# Keycloak: newest pg_dump of the keycloak database (no database-level statements)
KC_DUMP=${KC_DUMP:-$(find /mnt/backups/keycloak-db -maxdepth 1 -name 'keycloak-db_*.sql.gz' | sort | tail -n 1)}
log "Keycloak dump: $KC_DUMP ($(stat -c %s "$KC_DUMP") bytes)"
gzip -t "$KC_DUMP"
if gzip -dc "$KC_DUMP" | grep -nE '^\\connect|DATABASE|(CREATE|DROP|ALTER) ROLE'; then
    log "ABORT: the Keycloak dump has database-level statements"
    exit 1
fi
docker exec keycloak-db dropdb -U keycloak --if-exists "$KC_DB"
docker exec keycloak-db createdb -U keycloak "$KC_DB"
START=$(date +%s)
gzip -dc "$KC_DUMP" | grep -vE '^\\(restrict|unrestrict) ' \
    | docker exec -i keycloak-db psql -U keycloak -d "$KC_DB" -v ON_ERROR_STOP=1 -q > /dev/null
log "Keycloak restore took $(( $(date +%s) - START )) s"
compare keycloak-db keycloak keycloak "$KC_DB"
docker exec keycloak-db psql -U keycloak -d "$KC_DB" -At \
    -c "select 'realms '||string_agg(name, ', ' order by name) from realm" \
    -c "select 'users '||string_agg(username||'@'||(select name from realm r where r.id = u.realm_id), ', ') from user_entity u" \
    -c "select 'clients in home-lab '||string_agg(client_id, ', ' order by client_id) from client c where realm_id = (select id from realm where name = 'home-lab') and client_id not in ('account','account-console','admin-cli','broker','realm-management','security-admin-console')" \
    -c "select 'github links '||count(*) from federated_identity"

FINISHED=true
log "drill finished"
