# GraphHopper in Docker

Unofficial community images of the GraphHopper web server with the GraphHopper Maps user interface, for `linux/amd64` and `linux/arm64`, optionally behind an HTTP proxy.

By default, nothing external is requested. The browser only connects to your server, and the container only downloads the map data you configure. Every other external resource (background map, address search, elevation) has to be configured explicitly.

| Tag | Content |
| --- | --- |
| `latest`, `11`, `11.1` | Newest release of GraphHopper, its major version, and exactly this version |
| `11.1-20261227` | The release as built on this date (UTC), not changed by later rebuilds |
| `edge` | Development version, follows the `master` branch of upstream |
| `sha-<commit>` | One build of `edge` |

`latest`, `edge` and the tags of the newest release are rebuilt every Monday with updates of Java and Ubuntu, and only published if the tests succeed. Older versions stay available, but are no longer rebuilt.

A graph can usually not be used by another version. Pin at least the major version in production, and see [Updating](#updating). To decide yourself when to update, pin a tag with a date. It does not get updates of Java and Ubuntu.

## Quick start

Requires Docker with the Compose plugin.

```bash
mkdir graphhopper && cd graphhopper
curl -fLO https://raw.githubusercontent.com/hbre/graphhopper/main/docker/compose.yaml
curl -fL -o .env https://raw.githubusercontent.com/hbre/graphhopper/main/docker/.env.example
```

Edit `.env`, at least `OSM_DATA_URL` and `JAVA_OPTS`, and `HTTP_PROXY` and `HTTPS_PROXY` if the server needs a proxy. Then start the server:

```bash
docker compose up -d
docker compose logs -f
```

The first start downloads and imports the map data. Then GraphHopper Maps is available at <http://localhost:8989/maps/>, and the [API](web/api-doc.md) at `http://localhost:8989/route`. Later starts use the imported graph.

Without Compose:

```bash
docker run -d --name graphhopper -p 127.0.0.1:8989:8989 -v graphhopper-data:/data \
  -e OSM_DATA_URL=https://download.geofabrik.de/europe/germany/berlin-latest.osm.pbf \
  ghcr.io/hbre/graphhopper:latest
```

## Settings

| Variable | Default | Description |
| --- | --- | --- |
| `OSM_DATA_URL` | | Extract to download if there is neither a graph nor `OSM_FILE`, for example from [Geofabrik](https://download.geofabrik.de/) |
| `OSM_FILE` | `/data/data.osm.pbf` | OSM extract. Mount your own file here instead of setting `OSM_DATA_URL` |
| `GRAPH_LOCATION` | `/data/graph-cache` | Imported graph |
| `JAVA_OPTS` | `-XX:MaxRAMPercentage=75` | Options for Java, for example `-Xmx8g` |

The container runs as user 1000. A directory of the host mounted at `/data` has to be writable for this user. With a read-only file system, `/tmp` has to be a writable `tmpfs`.

### Memory

By default Java uses up to 75 % of the memory of the container, or of the host if the container has no limit. Set a limit (`--memory`) or `-Xmx`. An import needs much more memory than serving the graph, see the [deployment guide](core/deploy.md). If the memory is not sufficient, the container stops.

## HTTP proxy (optional)

If the server only has access to the internet through a proxy, set `HTTP_PROXY` and `HTTPS_PROXY`, for example to `http://proxy.example.com:3128`, and `NO_PROXY` for hosts which are reachable directly. The proxy is used for downloading `OSM_DATA_URL` and elevation data.

It is **not** used for:

- **Pulling images.** This is done by the Docker daemon, which has [its own proxy configuration](https://docs.docker.com/engine/daemon/proxy/).
- **Resources loaded by the browser**, such as the background map. Browsers use the proxy configuration of the computer of the user.
- **GTFS realtime feeds**, if you use them in your own config. They have their own [proxy setting](https://www.dropwizard.io/en/stable/manual/configuration.html#proxy) for the HTTP client.

Credentials in the URL of the proxy are only used for `OSM_DATA_URL`, not for elevation data. IP ranges in `NO_PROXY` are not supported for elevation data.

## External resources

All of them are disabled by default. Check the usage policy of a provider before you enable it: you are responsible for the requests of your users.

| Variable | Loaded by | Description |
| --- | --- | --- |
| `BASEMAP_URL` | Browser | Background map. Tile URL with `{z}`, `{x}` and `{y}`, or the URL of a MapLibre style |
| `BASEMAP_TYPE` | | `raster` (default) or `vector` for a MapLibre style |
| `BASEMAP_ATTRIBUTION` | | Attribution of the background map, may contain HTML. OpenStreetMap is added if it is not mentioned |
| `BASEMAP_EXTRA_ORIGINS` | Browser | Other origins used by a vector style, separated by spaces |
| `GEOCODING_URL` | Browser | Address search, compatible with the [geocoding API](https://docs.graphhopper.com/) of GraphHopper, for example a [converter](https://github.com/graphhopper/geocoder-converter) for Photon or Nominatim. Without it, coordinates can be entered |
| `GEOCODING_API_KEY` | | Key for `GEOCODING_URL`. It is visible to all users |
| `POI_SEARCH` | Browser | `true` also allows the search for points of interest with `overpass-api.de`. Requires `GEOCODING_URL` |
| `ELEVATION_PROVIDER` | Container | For example `srtm`, see [elevation](core/elevation.md). Downloads elevation data during the import |

Without a background map, GraphHopper Maps shows the roads of the routing graph. They come from your server. Smaller roads appear when zooming in.

The background maps of GraphHopper Maps are replaced by `BASEMAP_URL`. For example, use your own [OpenFreeMap tile server](https://github.com/hbre/openfreemap):

```shell
BASEMAP_URL=https://tiles.example.com/styles/positron
BASEMAP_TYPE=vector
BASEMAP_ATTRIBUTION=OpenFreeMap © OpenMapTiles
```

`ELEVATION_PROVIDER` only affects the import. Set it before the first start, or [import again](#updating).

### How requests are prevented

- The pages have a `Content-Security-Policy` which only allows the browser to load resources from your server and the configured origins. Everything else is blocked, including resources which are added by future versions.
- The list of background maps in GraphHopper Maps is replaced, so other providers cannot be selected.
- Automated tests run the image without internet access, record all requests sent to an HTTP proxy, and check the requests of GraphHopper Maps in a browser.

Links, for example to the imprint of GraphHopper, remain available. They are only opened when clicked. The location button uses the location service of the browser, which may contact its vendor.

The demo pages `/maps/pt/`, `/maps/isochrone/` and `/maps/map-matching/` have hard-coded background maps, which are blocked.

## Configuration

The default config is [`config-example.yml`](../config-example.yml) of the same version with these differences: the server is reachable from outside of the container, elevation is only used with `ELEVATION_PROVIDER`, elevation data is stored in `/data/elevation`, and logs are only written to the console.

To change it, for example to add profiles, copy the config out of the image, edit it and mount it at `/graphhopper/config.yml`:

```bash
docker run --rm ghcr.io/hbre/graphhopper:latest cat /graphhopper/default/config.yml > config.yml
```

Use `config-elevation.yml` instead if you use elevation. `OSM_FILE`, `GRAPH_LOCATION` and `ELEVATION_PROVIDER` replace `datareader.file`, `graph.location` and `graph.elevation.provider` of the config.

If you use a config from elsewhere, set `bind_host: 0.0.0.0` for the `application_connectors`. With `localhost` the server is not reachable from outside of the container.

Changes of the profiles, the encoded values or the elevation need a new import.

## Updating

New map data, changed profiles, or a new version that cannot read the old graph: delete the graph, and the OSM file if it should be downloaded again. The service is not available during the import. With Compose:

```bash
docker compose pull
docker compose down
docker compose run --rm graphhopper rm -rf /data/graph-cache /data/data.osm.pbf
docker compose up -d
```

To shorten the interruption, import into another directory first, and then change `GRAPH_LOCATION` to it. The command `import` ends after the import:

```bash
docker compose run --rm -e GRAPH_LOCATION=/data/graph-new -e OSM_FILE=/data/new.osm.pbf graphhopper import
```

## Operation

- The server uses plain HTTP and has no authentication. Use a reverse proxy for HTTPS, and restrict access there. It has to be served from the root of a host name, not from a path.
- The container is `starting` during the import and `healthy` as soon as it answers requests.
- The admin port 8990 is only reachable inside of the container.

## Building the image

```bash
docker build -f docker/Dockerfile --build-context docker=docker -t graphhopper .
docker/test/smoke-test.sh graphhopper core/files/andorra.osm.pbf
npm ci --prefix docker/test
docker/test/browser-test.sh graphhopper core/files/andorra.osm.pbf
```

The first build context is the GraphHopper source, so a checkout of a release tag can be used as well. In this case set `--build-arg GRAPHHOPPER_VERSION=11.1`, because the tags contain a snapshot version. `BUILD_IMAGE` and `BASE_IMAGE` replace the base images.

The build fails if a new version of GraphHopper changes the parts which the image adapts, see [`adapt-maps.sh`](../docker/adapt-maps.sh) and [`default-config.sh`](../docker/default-config.sh). It also fails if the license text of a library is missing, see [`docker/licenses`](../docker/licenses).

## License

GraphHopper and the files of this repository are licensed under the [Apache License 2.0](../LICENSE.txt), see also the [notice](../NOTICE.md). The Java code is unmodified. In GraphHopper Maps, the list of background maps is replaced and a `Content-Security-Policy` is added.

The images also contain software under other licenses, among them the LGPL, the EPL, and the GPL for Java and Ubuntu. The directory `/licenses` of the image contains all license texts, a list of the libraries, and where to find their source code. [Start with the `README.md`](../docker/licenses/README.md):

```bash
docker run --rm ghcr.io/hbre/graphhopper:latest cat /licenses/README.md
```

This project is not affiliated with or endorsed by GraphHopper GmbH.

The map data is © OpenStreetMap contributors, available under the [Open Database License](https://www.openstreetmap.org/copyright). Keep the attribution visible, also in your own applications which use the API.
