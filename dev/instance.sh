#!/bin/sh
# Runs a throwaway YT Zero instance for app development, reachable from this Mac only.
# Usage: dev/instance.sh start | stop | seed | logs | remove
set -eu
NAME=ytzero-dev
IMAGE=ghcr.io/pelski/ytzero:2026.12.13
BASE=http://127.0.0.1:3901

# Public image: an empty config avoids a missing credential helper of Docker Desktop.
pull() {
  docker image inspect "$IMAGE" >/dev/null 2>&1 && return
  host=$(docker context inspect --format '{{.Endpoints.docker.Host}}')
  config=$(mktemp -d)
  DOCKER_CONFIG="$config" DOCKER_HOST="$host" docker pull -q "$IMAGE"
  rm -r "$config"
}

case "${1:-}" in
  start)
    pull
    docker start "$NAME" 2>/dev/null || docker run -d --name "$NAME" \
      -p 127.0.0.1:3901:3001 -v ytzero-dev-data:/data \
      -e APP_URL=http://localhost:3901 -e TZ=Europe/Berlin -e YTZERO_DISCOVERY=0 \
      -e IDLE_TIMEOUT_SECONDS=120 -e REFRESH_INTERVAL_MINUTES=30 "$IMAGE"
    n=0
    until curl -sf "$BASE/api/health" >/dev/null; do
      n=$((n + 1)); [ "$n" -lt 60 ] || { echo "instance did not start"; exit 1; }
      sleep 1
    done
    echo "ready at $BASE" ;;
  seed)
    for channel in @kurzgesagt @NASA @BlenderOfficial @Computerphile @veritasium @TED; do
      curl -s -X POST "$BASE/api/channels" -H 'Content-Type: application/json' \
        -d "{\"url\":\"https://www.youtube.com/$channel\"}"; echo
    done ;;
  stop) docker stop "$NAME" ;;
  logs) docker logs --tail 80 "$NAME" ;;
  remove) docker rm -f "$NAME"; docker volume rm ytzero-dev-data ;;
  *) sed -n '2,3p' "$0"; exit 2 ;;
esac
