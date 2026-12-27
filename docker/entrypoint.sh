#!/usr/bin/env bash
# Configures the HTTP proxy and the external resources, downloads the OSM data if needed, then
# replaces itself with GraphHopper, which gets the signals.
#   server            import if there is no graph yet, then serve (default)
#   import            only import
#   anything else     run as is, for example a shell
set -euo pipefail

command="${1:-server}"
case "$command" in
  server | import) shift || true ;;
  *) exec "$@" ;;
esac

error() {
  echo "entrypoint: error: $1" >&2
  exit 1
}

warning() {
  echo "entrypoint: warning: $1" >&2
}

java_options=()

# --- HTTP proxy ---

# Usage: java_proxy http|https URL. Java does not know the proxy variables.
java_proxy() {
  local url="$2" address
  address="${url#*://}"
  address="${address%%/*}"
  if [[ "$address" == *@* ]]; then
    warning "Java does not support the credentials of the proxy, only the download of OSM_DATA_URL uses them"
    address="${address##*@}"
  fi
  [[ "$address" =~ ^([A-Za-z0-9.-]+)(:([0-9]+))?$ ]] || error "Not a valid proxy URL: http(s)://host:port is required"
  java_options+=("-D$1.proxyHost=${BASH_REMATCH[1]}" "-D$1.proxyPort=${BASH_REMATCH[3]:-80}")
}

# example.com and .example.com -> example.com and *.example.com, as curl does
java_no_proxy() {
  local entry entries hosts="localhost|127.*|[::1]"
  IFS=', ' read -r -a entries <<<"$1"
  for entry in "${entries[@]}"; do
    entry="${entry%%:*}"
    entry="${entry#\*}"
    entry="${entry#.}"
    if [ -z "$entry" ]; then
      hosts="*"
      break
    fi
    hosts="$hosts|$entry|*.$entry"
  done
  java_options+=("-Dhttp.nonProxyHosts=$hosts")
}

# Accept both spellings. curl ignores HTTP_PROXY in upper case.
export http_proxy="${http_proxy:-${HTTP_PROXY:-}}"
export https_proxy="${https_proxy:-${HTTPS_PROXY:-}}"
export no_proxy="${no_proxy:-${NO_PROXY:-}}"
[ -z "$http_proxy" ] || java_proxy http "$http_proxy"
[ -z "$https_proxy" ] || java_proxy https "$https_proxy"
[ -z "$http_proxy$https_proxy" ] || java_no_proxy "$no_proxy"

# --- External resources of GraphHopper Maps ---

# Usage: check_url NAME VALUE. Only allows characters which are safe in HTML attributes and Javascript.
check_url() {
  local pattern='^https?://[A-Za-z0-9.-]+(:[0-9]+)?(/[][A-Za-z0-9._~:/?#@!&()*+,=%{}-]*)?$'
  [[ -z "$2" || "$2" =~ $pattern ]] || error "$1 is not a valid http(s) URL: $2"
}

origin() {
  sed -E 's#^(https?://[^/]+).*$#\1#' <<<"$1"
}

json() {
  printf '"%s"' "$(tr -d '\r\n' <<<"$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/</\\u003c/g')"
}

configure_maps() {
  local source=/graphhopper/maps/com/graphhopper/maps target="$1/com/graphhopper/maps"
  local origins="" resource basemap=null show_graph=true csp page scripts

  check_url BASEMAP_URL "$BASEMAP_URL"
  check_url GEOCODING_URL "$GEOCODING_URL"
  [[ "$BASEMAP_TYPE" =~ ^(raster|vector)$ ]] || error "BASEMAP_TYPE must be 'raster' or 'vector': $BASEMAP_TYPE"
  [[ "$POI_SEARCH" =~ ^(true|false)$ ]] || error "POI_SEARCH must be 'true' or 'false': $POI_SEARCH"

  if [ -n "$BASEMAP_URL" ]; then
    [ -n "$BASEMAP_ATTRIBUTION" ] ||
      warning "BASEMAP_URL is set without BASEMAP_ATTRIBUTION, most tile providers require attribution"
    origins+=" $(origin "$BASEMAP_URL")"
    basemap="{type: $(json "$BASEMAP_TYPE"), url: $(json "$BASEMAP_URL"), attribution: $(json "$BASEMAP_ATTRIBUTION")}"
    show_graph=false
  fi
  if [ -n "$GEOCODING_URL" ]; then
    origins+=" $(origin "$GEOCODING_URL")"
    # Hard-coded in GraphHopper Maps, and only used together with the address search
    [ "$POI_SEARCH" = false ] || origins+=" https://overpass-api.de"
  fi
  # Vector styles may refer to tiles, fonts and icons on other hosts
  read -r -a extra <<<"$BASEMAP_EXTRA_ORIGINS"
  for resource in "${extra[@]}"; do
    check_url BASEMAP_EXTRA_ORIGINS "$resource"
    origins+=" $(origin "$resource")"
  done

  mkdir -p "$target"
  cp -R "$source/." "$target/"
  chmod -R u+w "$target"

  while IFS= read -r page; do
    scripts="'self' 'unsafe-inline'"
    # Vue compiles the templates of this page in the browser
    [[ "$page" != */isochrone/* ]] || scripts+=" 'unsafe-eval'"
    csp="default-src 'self'; script-src $scripts; worker-src 'self' blob:; object-src 'none'; base-uri 'self'; form-action 'self'"
    csp+="; style-src 'self' 'unsafe-inline'$origins; font-src 'self' data:$origins"
    csp+="; img-src 'self' data: blob:$origins; connect-src 'self' data: blob:$origins"
    sed -i "s#@CSP@#$csp#" "$page"
  done < <(find "$target" -name '*.html')

  cat >>"$target/config.js" <<CONFIG

// Modified by https://github.com/hbre/graphhopper: generated from the environment variables of the container
config.geocodingApi = $(json "${GEOCODING_URL:+${GEOCODING_URL%/}/}");
config.keys.graphhopper = $(json "$GEOCODING_API_KEY");
config.defaultTiles = 'Map';
window.graphHopperShowGraph = $show_graph;
window.adaptGraphHopperTiles = tiles => {
    const basemap = $basemap;
    const osm = '&copy; <a href="https://www.openstreetmap.org/copyright" target="_blank">OpenStreetMap</a> contributors';
    tiles.splice(0, tiles.length, basemap === null
        // An empty image. The roads of the routing graph are shown instead, they come from this server.
        ? {name: 'Map', type: 'raster', url: ['data:image/gif;base64,R0lGODlhAQABAAAAACH5BAEKAAEALAAAAAABAAEAAAICTAEAOw=='], attribution: osm}
        : {
            name: 'Map',
            type: basemap.type,
            url: basemap.type === 'raster' ? [basemap.url] : basemap.url,
            // The routes are based on OpenStreetMap, so it has to be named with every background map
            attribution: /openstreetmap/i.test(basemap.attribution)
                ? basemap.attribution
                : [osm, basemap.attribution].filter(Boolean).join(', '),
            maxZoom: 19,
        });
    return tiles;
};
CONFIG
  echo "External origins allowed in the browser:${origins:- none}"
}

# --- OSM data ---

prepare_data() {
  if [ ! -w /data ]; then
    warning "/data is not writable for user $(id -u), imports and downloads will fail"
  fi
  # GraphHopper also takes this file as the sign of a finished import. The OSM data is not needed then.
  if [ -e "$GRAPH_LOCATION/properties" ]; then
    return
  fi
  if [ ! -e "$OSM_FILE" ]; then
    [ -n "$OSM_DATA_URL" ] ||
      error "No map data: mount an OSM extract at $OSM_FILE, or set OSM_DATA_URL to download one, for example from https://download.geofabrik.de/"
    echo "Downloading $OSM_DATA_URL to $OSM_FILE"
    # Only a complete download gets the final name. A partial one is not continued, because extracts
    # are replaced daily and the result would mix two files.
    curl --fail --location --proto '=http,https' --retry 5 --retry-connrefused --no-progress-meter \
      --output "$OSM_FILE.part" "$OSM_DATA_URL"
    mv "$OSM_FILE.part" "$OSM_FILE"
  fi
  echo "No graph in $GRAPH_LOCATION, importing $OSM_FILE"
}

maps_directory=$(mktemp -d)
if [ "$command" = server ]; then
  configure_maps "$maps_directory"
fi
prepare_data

# A mounted config, or one of the two default configs
config=/graphhopper/config.yml
if [ ! -e "$config" ]; then
  config="/graphhopper/default/config${ELEVATION_PROVIDER:+-elevation}.yml"
fi
echo "Using $config"
if [ -n "$ELEVATION_PROVIDER" ]; then
  # Properties only replace settings which exist
  grep -qE '^ *graph\.elevation\.provider:' "$config" ||
    error "ELEVATION_PROVIDER requires the setting graph.elevation.provider in $config"
  java_options+=("-Ddw.graphhopper.graph.elevation.provider=$ELEVATION_PROVIDER")
fi

# Word splitting is intended, JAVA_OPTS holds several options.
# shellcheck disable=SC2086
exec java \
  -XX:+ExitOnOutOfMemoryError \
  --enable-native-access=ALL-UNNAMED \
  "${java_options[@]}" \
  -Ddw.graphhopper.datareader.file="$OSM_FILE" \
  -Ddw.graphhopper.graph.location="$GRAPH_LOCATION" \
  $JAVA_OPTS \
  -cp "$maps_directory:/graphhopper/graphhopper.jar" \
  com.graphhopper.application.GraphHopperApplication "$command" "$@" "$config"
