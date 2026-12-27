# GraphHopper web server and GraphHopper Maps as a container. See docs/docker.md.
#
# The build context is the GraphHopper source to build, including .git (it becomes part of /info).
# The files of this directory come from the separate context "docker", so the same Dockerfile
# builds this branch and the release tags of upstream. Build from the repo root:
#   docker build -f docker/Dockerfile --build-context docker=docker -t graphhopper .

# Overridable for internal registries and mirrors.
ARG BUILD_IMAGE=maven:3-eclipse-temurin-25-noble
# Not Alpine: the native WebP library, used for elevation from PMTiles, needs glibc.
ARG BASE_IMAGE=eclipse-temurin:25-jre-noble

FROM ${BUILD_IMAGE} AS build
WORKDIR /src
COPY . .
# The poms of release tags contain a snapshot version. Upstream sets the version when publishing,
# and so does this build. Empty keeps the version of the pom.
ARG GRAPHHOPPER_VERSION=
RUN --mount=type=cache,target=/root/.m2/repository,sharing=locked \
    set -eu; \
    git config --global --add safe.directory /src; \
    if [ -n "$GRAPHHOPPER_VERSION" ]; then \
        mvn -B -ntp -q versions:set -DnewVersion="$GRAPHHOPPER_VERSION" -DgenerateBackupPoms=false; \
    fi; \
    mvn -B -ntp -pl web -am -DskipTests package; \
    mkdir /out; \
    rm -f web/target/original-*.jar; \
    cp web/target/graphhopper-web-*.jar /out/graphhopper.jar

COPY --from=docker --chmod=755 default-config.sh /usr/local/bin/default-config
RUN default-config config-example.yml /out/default

COPY --from=docker --chmod=755 adapt-maps.sh /usr/local/bin/adapt-maps
RUN adapt-maps /out/graphhopper.jar /out/maps

FROM ${BASE_IMAGE}
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && userdel --remove ubuntu 2>/dev/null \
    && useradd --uid 1000 --user-group --no-create-home --home-dir /data graphhopper \
    && install -d -o graphhopper -g graphhopper /data

WORKDIR /graphhopper
COPY --from=build /out/graphhopper.jar ./
COPY --from=build /out/default ./default
COPY --from=build /out/maps ./maps
COPY --from=build /src/LICENSE.txt /src/NOTICE.md /licenses/
COPY --from=docker --chmod=755 entrypoint.sh /usr/local/bin/graphhopper-entrypoint

ENV OSM_FILE=/data/data.osm.pbf \
    OSM_DATA_URL= \
    GRAPH_LOCATION=/data/graph-cache \
    JAVA_OPTS=-XX:MaxRAMPercentage=75

# External resources, all disabled by default. See docs/docker.md.
ENV ELEVATION_PROVIDER= \
    BASEMAP_URL= \
    BASEMAP_TYPE=raster \
    BASEMAP_ATTRIBUTION= \
    BASEMAP_EXTRA_ORIGINS= \
    GEOCODING_URL= \
    GEOCODING_API_KEY= \
    POI_SEARCH=false

USER graphhopper
VOLUME /data
EXPOSE 8989

# The server only answers once the import is done, which takes hours for large regions. Failures in
# the start period do not count, and the first success ends it.
HEALTHCHECK --interval=30s --timeout=5s --start-period=48h --start-interval=5s \
    CMD ["curl", "-fsS", "--noproxy", "*", "-o", "/dev/null", "http://127.0.0.1:8989/health"]

ENTRYPOINT ["graphhopper-entrypoint"]
CMD ["server"]
