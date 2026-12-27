#!/usr/bin/env bash
# Creates adapted copies of the files of GraphHopper Maps which refer to external resources. In the
# image they precede the originals in the classpath, so neither the sources nor the jar are changed.
#
#   HTML files  get a Content-Security-Policy, which the entrypoint fills in
#   bundle      asks window.adaptGraphHopperTiles (config.js) for the list of background maps, which
#               is hard-coded otherwise, and whether to show the roads of the routing graph
#   config.js   unchanged, the entrypoint appends the settings
#
# Fails if a newer version of GraphHopper Maps does not contain the expected code.
#
# Usage: adapt-maps.sh <graphhopper.jar> <target directory>
set -euo pipefail
export LC_ALL=C

jar="$(realpath "$1")"
mkdir -p "$2"
cd "$2"
jar xf "$jar" com/graphhopper/maps
cd com/graphhopper/maps

id='[A-Za-z0-9_$]+'
tiles="static getInitialState\(\)\{const ($id)=($id)\.find\("
graph='routingGraphEnabled:!1,urbanDensityEnabled:!1'

mapfile -t bundles < <(grep -lE "$tiles" ./*.js)
if [ "${#bundles[@]}" != 1 ] ||
  [ "$(grep -oE "$tiles" "${bundles[0]}" | wc -l)" != 1 ] ||
  [ "$(grep -oF "$graph" "${bundles[0]}" | wc -l)" != 1 ]; then
  echo "The code of GraphHopper Maps has changed, adapt-maps.sh has to be updated" >&2
  exit 1
fi
bundle="${bundles[0]}"
sed -E -i \
  -e "s/$tiles/static getInitialState(){const \1=window.adaptGraphHopperTiles(\2).find(/" \
  -e "s/$graph/routingGraphEnabled:window.graphHopperShowGraph,urbanDensityEnabled:!1/" "$bundle"

# The Apache License requires a notice in modified files
notice='Modified by https://github.com/hbre/graphhopper, see /licenses/README.md in the image'
sed -i "1s|^|/*! $notice */|" "$bundle"

mapfile -t pages < <(find . -name '*.html')
for page in "${pages[@]}"; do
  sed -i 's|<head>|<head><meta http-equiv="Content-Security-Policy" content="@CSP@"/><meta http-equiv="x-dns-prefetch-control" content="off"/>|; $a <!-- '"$notice"' -->' "$page"
  if [ "$(grep -o '@CSP@' "$page" | wc -l)" != 1 ]; then
    echo "No <head> in $page" >&2
    exit 1
  fi
done

find . -type f ! -name '*.html' ! -path ./config.js ! -path "$bundle" -delete
find . -type d -empty -delete
find . -type f
