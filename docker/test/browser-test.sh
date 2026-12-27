#!/usr/bin/env bash
# Tests in Google Chrome that GraphHopper Maps works and requests nothing from other hosts, unless
# configured. Requires Node.js, Chrome, and "npm ci" in this directory.
#
# Usage: docker/test/browser-test.sh <image> <OSM file>
# Env: DOCKER (default docker, for example podman), SCREENSHOTS (optional directory)
set -euo pipefail

image="${1:?image is required}"
osm_file="$(realpath "${2:?OSM file is required}")"
directory="$(dirname "$(realpath "$0")")"
DOCKER="${DOCKER:-docker}"
name="graphhopper-browser-test-$$"

cleanup() {
  status=$?
  "$DOCKER" rm -f -v "$name-default" "$name-raster" "$name-vector" >/dev/null 2>&1 || true
  exit "$status"
}
trap cleanup EXIT

# Usage: start NAME [docker options]
start() {
  local container="$name-$1"
  shift
  "$DOCKER" run -d --name "$container" -p 127.0.0.1::8989 \
    -v "$osm_file:/osm/data.osm.pbf:ro" -e OSM_FILE=/osm/data.osm.pbf -e JAVA_OPTS=-Xmx512m \
    "$@" "$image" >/dev/null
  url="http://$("$DOCKER" port "$container" 8989/tcp | head -n 1)"
  for _ in $(seq 60); do
    if curl -fs -o /dev/null "$url/health"; then
      return
    fi
    sleep 1
  done
  "$DOCKER" logs --tail 60 "$container" >&2
  exit 1
}

start default
default="$url"
start raster -e "BASEMAP_URL=https://tiles.test/{z}/{x}/{y}.png" -e "BASEMAP_ATTRIBUTION=Test \"tiles\"" \
  -e GEOCODING_URL=https://geocoding.test/api
raster="$url"
start vector -e BASEMAP_TYPE=vector -e BASEMAP_URL=https://style.test/style.json \
  -e BASEMAP_EXTRA_ORIGINS="https://vector.test"
node "$directory/browser-test.js" "$default" "$raster" "$url"
