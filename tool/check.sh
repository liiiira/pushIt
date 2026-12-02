#!/usr/bin/env sh
# Local gate: run before every push (docs/CONVENTIONS.md §10 and §11).
#   tool/check.sh            both gates
#   tool/check.sh flutter    the app only
#   tool/check.sh backend    the Django API only
set -eu
cd "$(dirname "$0")/.."

target="${1:-all}"
case "$target" in
  all | flutter | backend) ;;
  *)
    echo "usage: tool/check.sh [all|flutter|backend]" >&2
    exit 2
    ;;
esac

flutter_gate() {
  echo '==> gen-l10n'
  flutter gen-l10n
  echo '==> format'
  dart format --output=none --set-exit-if-changed .
  echo '==> analyze'
  flutter analyze --fatal-infos
  echo '==> test'
  flutter test
}

backend_services() {
  # CI provides its own service containers.
  if [ -n "${CI:-}" ]; then
    return
  fi
  # Podman without a Docker daemon: use its Docker API socket.
  if ! docker info >/dev/null 2>&1; then
    podman_socket="/run/user/$(id -u)/podman/podman.sock"
    if [ -S "$podman_socket" ]; then
      export DOCKER_HOST="unix://$podman_socket"
    fi
  fi
  echo '==> backend services (db, redis, s3)'
  docker compose up -d --wait db redis s3
}

backend_gate() {
  (
    cd backend
    backend_services
    echo '==> uv sync'
    uv sync --frozen
    echo '==> ruff format'
    uv run ruff format --check .
    echo '==> ruff check'
    uv run ruff check .
    echo '==> import contracts'
    PYTHONPATH=. uv run lint-imports
    echo '==> migrations'
    uv run python manage.py makemigrations --check --dry-run
    echo '==> pytest'
    uv run pytest
  )
}

if [ "$target" != backend ]; then
  flutter_gate
fi
if [ "$target" != flutter ]; then
  backend_gate
fi

echo 'All checks passed.'
