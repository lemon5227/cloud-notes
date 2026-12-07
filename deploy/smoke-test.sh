#!/usr/bin/env bash
# End-to-end test of an image BEFORE it is pushed: starts the real stack
# (compose.yaml + PostgreSQL) with deploy.sh, exactly as on the VM, then
#   1. checks /healthz and /version,
#   2. saves a note through the web form and reads it back,
#   3. replaces the web container and the db container (a redeployment),
#   4. checks that the note is still there (the named volume works).
#
# Usage: deploy/smoke-test.sh <image> <expected version>
# CI runs it in the `image` job; locally:
#   docker build -t cloud-notes:dev --build-arg APP_VERSION=dev . && deploy/smoke-test.sh cloud-notes:dev dev
set -euo pipefail

IMAGE="$1"
EXPECTED_VERSION="$2"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
PORT="${SMOKE_PORT:-8080}"
URL="http://localhost:$PORT"

export DEPLOY_DIR=$(mktemp -d)
export HTTP_PORT="$PORT"
export COMPOSE_PROJECT_NAME="cloud-notes-smoke"   # never touches a real stack

# A throw-away password, generated here, never stored.
cat > "$DEPLOY_DIR/db.env" <<EOF
POSTGRES_USER=notes
POSTGRES_DB=notes
POSTGRES_PASSWORD=$(openssl rand -hex 16)
EOF

cleanup() {
  status=$?
  if [ "$status" -ne 0 ]; then
    (cd "$DEPLOY_DIR" && docker compose logs --tail 60) || true
  fi
  (cd "$DEPLOY_DIR" && docker compose down -v) >/dev/null 2>&1 || true
  rm -rf "$DEPLOY_DIR"
  exit "$status"
}
trap cleanup EXIT

base64_file() { base64 < "$1" | tr -d '\n'; }

echo "--- deploy with deploy.sh"
bash "$ROOT/deploy/deploy.sh" "$IMAGE" "$(base64_file "$ROOT/compose.yaml")"

echo "--- /healthz and /version"
test "$(curl -fsS "$URL/healthz")" = "ok"
test "$(curl -fsS "$URL/version")" = "$EXPECTED_VERSION"

echo "--- save a note and read it back"
NOTE="smoke test note $RANDOM"
curl -fsS -o /dev/null -X POST --data-urlencode "body=$NOTE" "$URL/notes"
curl -fsS "$URL/" | grep -q "$NOTE"

echo "--- replace both containers, as a redeployment or VM restart would"
(cd "$DEPLOY_DIR" && docker compose up -d --force-recreate --wait --wait-timeout 120)
curl -fsS "$URL/" | grep -q "$NOTE"

echo "SMOKE TEST PASSED: health, version, write, read, persistence across container replacement"
