#!/usr/bin/env bash
# Tests the image in a network without internet access:
#   1. By default it works offline: import, health, routing, GraphHopper Maps, restart, clean stop.
#   2. With an HTTP proxy, all downloads use the proxy, and nothing else is requested.
#
# Usage: docker/test/smoke-test.sh <image> <OSM file> [expected version]
# Env: DOCKER (default docker, for example podman)
set -euo pipefail

image="${1:?image is required}"
osm_file="$(realpath "${2:?OSM file is required}")"
version="${3:-}"
directory="$(dirname "$(realpath "$0")")"
DOCKER="${DOCKER:-docker}"
PROXY_IMAGE="${PROXY_IMAGE:-docker.io/library/python:3-alpine}"
name="graphhopper-test-$$"

cleanup() {
  status=$?
  if [ "$status" != 0 ]; then
    for container in "$name" "$name-proxied" "$name-proxy"; do
      echo "--- Log of $container" >&2
      "$DOCKER" logs --tail 60 "$container" >&2 || true
    done
  fi
  "$DOCKER" rm -f -v "$name" "$name-proxied" "$name-proxy" >/dev/null 2>&1 || true
  "$DOCKER" network rm "$name" >/dev/null 2>&1 || true
  [ -z "${config:-}" ] || rm -rf "$config"
  exit "$status"
}
trap cleanup EXIT

fail() {
  echo "FAILED: $1" >&2
  exit 1
}

# Requests are sent inside of the container, because an internal network does not publish ports.
get() {
  "$DOCKER" exec "$1" curl -fsS --noproxy '*' "http://127.0.0.1:8989$2"
}

wait_until_ready() {
  for _ in $(seq 60); do
    if get "$1" /health >/dev/null 2>&1; then
      return
    fi
    [ "$("$DOCKER" inspect -f '{{.State.Running}}' "$1")" = true ] || fail "$1 has stopped"
    sleep 1
  done
  fail "$1 is not ready after 60 seconds"
}

# Every profile of the default config has to find a route
check_routes() {
  local profile profiles
  profiles=$(get "$1" /info | jq -r '.profiles[].name')
  [ -n "$profiles" ] || fail "No profiles"
  for profile in $profiles; do
    get "$1" "/route?point=42.5063,1.5218&point=42.5439,1.7336&profile=$profile" |
      jq -e '.paths[0].distance > 10000' >/dev/null || fail "No route for $profile"
  done
}

# As restricted as docker/compose.yaml
run() {
  local container="$1"
  shift
  "$DOCKER" run -d --name "$container" --network "$name" \
    --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges \
    "$@" "$image" >/dev/null
}

"$DOCKER" network create --internal "$name" >/dev/null

echo "== Offline"
run "$name" -v "$osm_file:/osm/data.osm.pbf:ro" -e OSM_FILE=/osm/data.osm.pbf -e JAVA_OPTS=-Xmx1g
wait_until_ready "$name"
check_routes "$name"

info=$(get "$name" /info)
if [ -n "$version" ]; then
  jq -e --arg v "$version" '.version == $v' <<<"$info" >/dev/null ||
    fail "Expected version $version, got $(jq -r .version <<<"$info")"
fi
jq -e '.elevation == false' <<<"$info" >/dev/null || fail "Elevation is enabled by default"

for page in /maps/ /maps/pt/ /maps/isochrone/ /maps/map-matching/; do
  policy=$(get "$name" "$page" | grep -oE 'http-equiv="Content-Security-Policy" content="[^"]*"') ||
    fail "No Content-Security-Policy in $page"
  [[ "$policy" != *://* ]] || fail "External origins are allowed in $page: $policy"
done
grep -qF "config.geocodingApi = \"\"" <<<"$(get "$name" /maps/config.js)" || fail "Geocoding is enabled"

for file in README.md LICENSE.txt NOTICE.md java/THIRD-PARTY.txt maps/THIRD-PARTY.txt \
  maps/graphhopper-maps/NOTICE.md common/LGPL-3.txt common/EPL-2.0.txt; do
  "$DOCKER" exec "$name" test -s "/licenses/$file" || fail "/licenses/$file is missing"
done

"$DOCKER" restart "$name" >/dev/null
wait_until_ready "$name"
check_routes "$name"
imports=$("$DOCKER" logs "$name" 2>&1 | grep -c '^No graph in')
[ "$imports" = 1 ] || fail "Expected one import, got $imports"

"$DOCKER" stop -t 20 "$name" >/dev/null
code=$("$DOCKER" inspect -f '{{.State.ExitCode}}' "$name")
# 143: Java ended by SIGTERM after its shutdown hooks. 137 would be a kill after the timeout.
[[ "$code" =~ ^(0|143)$ ]] || fail "Unclean stop, exit code $code"

echo "== HTTP proxy"
"$DOCKER" run -d --name "$name-proxy" --network "$name" --network-alias proxy \
  -v "$directory/proxy.py:/proxy.py:ro" -v "$osm_file:/data.osm.pbf:ro" \
  "$PROXY_IMAGE" python /proxy.py /data.osm.pbf >/dev/null
for _ in $(seq 20); do
  if "$DOCKER" exec "$name-proxy" nc -z 127.0.0.1 3128; then break; fi
  sleep 0.5
done
# Also tests a mounted config
config=$(mktemp -d)
chmod 755 "$config"
"$DOCKER" run --rm --network none "$image" cat /graphhopper/default/config-elevation.yml |
  awk '{ print } /^  graph.elevation.provider:/ { print "  graph.elevation.base_url: http://elevation.test/" }' >"$config/config.yml"
run "$name-proxied" -v "$config/config.yml:/graphhopper/config.yml:ro" -e HTTP_PROXY=http://proxy:3128 -e HTTPS_PROXY=http://proxy:3128 \
  -e OSM_DATA_URL=http://osm.test/data.osm.pbf -e ELEVATION_PROVIDER=srtm \
  -e JAVA_OPTS=-Xmx1g
wait_until_ready "$name-proxied"
check_routes "$name-proxied"
get "$name-proxied" /info | jq -e '.elevation == true' >/dev/null || fail "Elevation is not enabled"
requests=$("$DOCKER" logs "$name-proxy" 2>&1 | grep '^REQUEST')
[ "$(grep -c ' http://osm.test/data.osm.pbf$' <<<"$requests")" = 1 ] || fail "OSM data was not downloaded once: $requests"
grep -q ' http://elevation.test/' <<<"$requests" || fail "Elevation data was not requested from the proxy: $requests"
unexpected=$(grep -vE ' http://(osm|elevation)\.test/' <<<"$requests" || true)
[ -z "$unexpected" ] || fail "Unexpected requests: $unexpected"

echo "OK: $image, version $(jq -r .version <<<"$info")"
