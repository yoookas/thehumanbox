#!/usr/bin/env bash
# Back up the world served by a The Human Box container.
#
#   scripts/backup-world.sh [destination-dir]
#
# Run on the Docker host next to compose.yaml. The container is stopped with
# `docker stop` first, so the server writes its final save (SIGTERM) and
# SQLite closes cleanly; then /data is copied, the container is started again
# and the copy is archived. Environment:
#   THB_CONTAINER  container name (default: thehumanbox)
#   THB_KEEP       archives to keep (default: 7)
set -euo pipefail

container=${THB_CONTAINER:-thehumanbox}
dest=${1:-./backups}
keep=${THB_KEEP:-7}
stamp=$(date +%Y%m%d-%H%M%S)

if ! docker inspect "$container" >/dev/null 2>&1; then
  echo "container $container not found" >&2
  exit 1
fi

mkdir -p "$dest"
was_running=$(docker inspect -f '{{.State.Running}}' "$container")

restart_if_needed() {
  local status=$?
  if [ "$was_running" = "true" ] && \
     [ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" != "true" ]; then
    docker start "$container" >/dev/null || echo "failed to restart $container" >&2
  fi
  exit "$status"
}
trap restart_if_needed EXIT

staging=$(mktemp -d "$dest/.backup.XXXXXX")
if [ "$was_running" = "true" ]; then
  # 60 s for the final save; SIGTERM is the normal shutdown path.
  docker stop -t 60 "$container" >/dev/null
fi
docker cp -- "$container:/data" "$staging/data"
if [ "$was_running" = "true" ]; then
  docker start "$container" >/dev/null
fi

archive="$dest/thehumanbox-data-$stamp.tar.gz"
tar -C "$staging" -czf "$archive" data
rm -rf "$staging"

# Keep the newest $keep archives.
ls -1t "$dest"/thehumanbox-data-*.tar.gz 2>/dev/null \
  | tail -n "+$((keep + 1))" \
  | xargs -r rm -f

echo "$archive"
