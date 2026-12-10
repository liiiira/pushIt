#!/usr/bin/env bash
# Smoke test of the production stack (backend/compose.prod.yaml) on this
# machine: builds it, starts it behind Caddy on high ports with throwaway
# secrets, checks what a deploy relies on, then removes it, volumes included.
# Run it after changing the stack (docs/BACKEND.md §8).
# Podman: DOCKER_HOST=unix:///run/user/$UID/podman/podman.sock
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
http_port="${SMOKE_HTTP_PORT:-8080}"
https_port="${SMOKE_HTTPS_PORT:-8443}"

compose() {
  docker compose -p pushit-smoke -f "$root/backend/compose.prod.yaml" \
    --env-file "$work/env" "$@"
}
cleanup() {
  compose down -v --remove-orphans >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

secret() { python3 -c "import secrets; print(secrets.token_urlsafe(32))"; }
fernet_key() {
  python3 -c "import base64, os; print(base64.urlsafe_b64encode(os.urandom(32)).decode())"
}

cat > "$work/env" <<EOF
ENV_FILE=$work/env
DOMAIN=localhost
HTTP_PORT=$http_port
HTTPS_PORT=$https_port
POSTGRES_PASSWORD=$(secret)
DJANGO_SECRET_KEY=$(secret)
FIELD_ENCRYPTION_KEYS=$(fernet_key)
# Never called: the checks below don't touch storage.
S3_ENDPOINT_URL=https://smoke.r2.cloudflarestorage.com
S3_ACCESS_KEY_ID=smoke
S3_SECRET_ACCESS_KEY=smoke
S3_BACKUP_BUCKET=pushit-backups
EOF

if ! compose up -d --build --wait --wait-timeout 300; then
  compose logs --tail 40
  exit 1
fi

failed=0
check() { # what, expected, actual
  if [[ "$2" == "$3" ]]; then
    echo "ok    $1"
  else
    echo "FAIL  $1: expected '$2', got '$3'"
    failed=1
  fi
}
status() { curl -sk -o /dev/null -w '%{http_code}' "$@"; }

https="https://localhost:$https_port"
check "health through Caddy" '{"status":"ok"}' "$(curl -sk "$https/api/v1/health")"
check "HTTP redirects to HTTPS" 308 "$(status "http://localhost:$http_port/api/v1/health")"
check "HSTS" 1 "$(curl -skI "$https/api/v1/health" | grep -ci '^strict-transport-security:')"
check "admin sign-in page" 200 "$(status "$https/admin/login/")"
check "static files from Caddy" 200 "$(status "$https/static/admin/css/base.css")"
check "migrations applied" 0 "$(compose exec -T api python manage.py migrate --check >/dev/null 2>&1; echo $?)"
check "pg_dump in the worker reaches the database" 0 "$(compose exec -T worker sh -c 'pg_dump --format=custom --file=/tmp/smoke.dump "$DATABASE_URL"' >/dev/null 2>&1; echo $?)"
check "worker answers" 1 "$(compose exec -T worker celery -A config inspect ping 2>/dev/null | grep -c pong)"
# Docker prints nothing for a port that isn't published, Podman ':0'.
published() { [[ "$(compose port "$1" "$2" 2>/dev/null)" =~ :[1-9] ]] && echo yes || echo no; }
check "database not published" no "$(published db 5432)"
check "redis not published" no "$(published redis 6379)"

exit "$failed"
