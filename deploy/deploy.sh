#!/usr/bin/env bash
# Releases one application version with Docker Compose.
#
# Runs ON THE VM as root: the pipeline sends this file through
#   az vm run-command invoke --scripts @deploy/deploy.sh \
#     --parameters IMAGE=<image> COMPOSE_B64=<compose.yaml as base64>
# so no SSH port is needed. Run command turns each NAME=value parameter into
# an environment variable of the script. The CI smoke test runs the same file
# on the runner with positional arguments (DEPLOY_DIR = a temporary directory).
#
#   IMAGE / $1        image to run, e.g. ghcr.io/<owner>/cloud-notes:sha-<commit>
#   COMPOSE_B64 / $2  compose.yaml of the same commit, base64-encoded
#
# db.env (the database password) is NOT sent: cloud-init wrote it into
# DEPLOY_DIR when OpenTofu created the VM. The PostgreSQL data stays in the
# named volume cloud-notes_pgdata; this script never removes volumes.
set -euo pipefail

IMAGE="${IMAGE:-${1:?usage: deploy.sh <image> <compose.yaml base64>}}"
COMPOSE_B64="${COMPOSE_B64:-${2:?usage: deploy.sh <image> <compose.yaml base64>}}"
DIR="${DEPLOY_DIR:-/opt/cloud-notes}"

if [ -z "${DEPLOY_DIR:-}" ]; then
  # On the VM: make sure first-boot provisioning (Docker install) has finished.
  cloud-init status --wait >/dev/null || true
fi

cd "$DIR"
if [ ! -f db.env ]; then
  echo "DEPLOY_FAILED: $DIR/db.env is missing (did cloud-init run?)"
  exit 1
fi

# Keep the running version so that a failed release can be undone.
PREVIOUS_IMAGE=$(sed -n 's/^APP_IMAGE=//p' .env 2>/dev/null || true)
[ -f compose.yaml ] && cp compose.yaml compose.yaml.previous

echo "$COMPOSE_B64" | base64 -d > compose.yaml
printf 'APP_IMAGE=%s\n' "$IMAGE" > .env       # read by Compose: ${APP_IMAGE}

echo "Deploying $IMAGE (previous: ${PREVIOUS_IMAGE:-none})"
# --pull missing: images are tagged with the commit SHA and never change, so
#                 an image already on the VM need not be pulled again.
# --wait:         return only when every container is healthy (healthchecks
#                 in compose.yaml), or fail after the timeout.
if docker compose up -d --pull missing --quiet-pull --wait --wait-timeout 120 --remove-orphans; then
  docker compose ps
  if [ -z "${DEPLOY_DIR:-}" ]; then
    # On the VM only: delete this app's images that no container uses and that
    # are older than 3 days, so the disk does not fill up. A rollback to an
    # older version simply pulls it from GHCR again.
    docker image prune -af --filter "until=72h" \
      --filter "label=org.opencontainers.image.title=cloud-notes" >/dev/null || true
  fi
  echo "DEPLOY_OK $IMAGE"
  exit 0
fi

echo "The new version did not become healthy. Last log lines:"
docker compose logs --tail 40 web || true
if [ -n "$PREVIOUS_IMAGE" ] && [ "$PREVIOUS_IMAGE" != "$IMAGE" ]; then
  echo "Restoring the previous version $PREVIOUS_IMAGE"
  [ -f compose.yaml.previous ] && cp compose.yaml.previous compose.yaml
  printf 'APP_IMAGE=%s\n' "$PREVIOUS_IMAGE" > .env
  docker compose up -d --wait --wait-timeout 120 || true
fi
echo "DEPLOY_FAILED $IMAGE"
exit 1
