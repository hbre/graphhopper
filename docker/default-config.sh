#!/usr/bin/env bash
# Creates the default configs from the example config of the same version, adapted to a container:
# reachable from outside, elevation cache in the volume, logs only to the console. The admin port
# stays local.
#
#   config.yml            without elevation, because the data is downloaded from external servers
#   config-elevation.yml  used if ELEVATION_PROVIDER is set
#
# Fails if a newer version of the example does not contain the expected settings.
#
# Usage: default-config.sh <config-example.yml> <target directory>
set -euo pipefail

mkdir -p "$2"
config="$2/config.yml"
elevation="$2/config-elevation.yml"

fail() {
  echo "The example config has changed, default-config.sh has to be updated: $1" >&2
  exit 1
}

{
  sed -e '0,/bind_host: localhost/s//bind_host: 0.0.0.0/' \
    -e 's|^  # graph.elevation.provider:|  graph.elevation.provider:|' \
    -e 's|^  # graph.elevation.cache_dir:.*|  graph.elevation.cache_dir: /data/elevation|' \
    -e '/^logging:/,$d' "$1"
  cat <<'LOGGING'
logging:
  appenders:
    - type: console
      time_zone: UTC
      log_format: "%d{yyyy-MM-dd HH:mm:ss.SSS} [%thread] %-5level %logger{36} - %msg%n"
  loggers:
    # One line per questionable OSM object, set to DEBUG to see them
    "com.graphhopper.osm_warnings": "OFF"
LOGGING
} >"$elevation"

# The slope can only be used with elevation
sed -E -e '/^ *#/b' \
  -e 's/^  graph.elevation.provider:.*/  graph.elevation.provider: ""/' \
  -e 's/, *[a-z]+_elevation\.json//g' \
  -e 's/ (average|max)_slope,//g' "$elevation" >"$config"

for file in "$config" "$elevation"; do
  [ "$(grep -c 'bind_host: 0.0.0.0' "$file")" = 1 ] || fail "application connector"
  [ "$(grep -c 'bind_host: localhost' "$file")" = 1 ] || fail "admin connector"
  grep -q '^  graph.elevation.cache_dir: /data/elevation$' "$file" || fail "elevation cache"
  # Java properties can only replace settings which exist
  [ "$(grep -c '^  graph.elevation.provider:' "$file")" = 1 ] || fail "elevation provider"
  ! grep -q 'type: file' "$file" || fail "log files"
done
! grep -vE '^ *#' "$config" | grep -E '_elevation|_slope|elevation.provider: *[^" ]' || fail "elevation"
