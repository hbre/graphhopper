# Licenses of this image

This is an unofficial community image of [GraphHopper](https://github.com/graphhopper/graphhopper).
It is not affiliated with or endorsed by GraphHopper GmbH. GraphHopper is a trademark of its owner.

The sources of the image are at <https://github.com/hbre/graphhopper>. The labels of the image
contain the revision and the version of GraphHopper.

## GraphHopper and GraphHopper Maps

Apache License 2.0, see `LICENSE.txt` and `NOTICE.md`, and `maps/graphhopper-maps/`.

The Java code of GraphHopper is unmodified. These files of GraphHopper Maps are modified copies, in
`/graphhopper/maps`. They contain a notice about the modification:

- the main JavaScript bundle: the list of background maps is replaced
- the HTML pages: a `Content-Security-Policy` is added
- `config.js`: settings of the container are appended

## Included software

- `java/THIRD-PARTY.txt` lists the Java libraries in `graphhopper.jar` with their licenses and
  websites. The other files in `java/` are the license texts and notices of the libraries.
- `maps/THIRD-PARTY.txt` lists the JavaScript libraries of GraphHopper Maps. Some of them may only be
  used for building it.
- `other/` contains the licenses of source code, fonts and native libraries which are included in
  GraphHopper, GraphHopper Maps or one of the libraries. Depending on the version not all of them are used.
- `common/` contains the texts of the licenses which are used by several libraries.
- `/opt/java/openjdk/legal` and `/opt/java/openjdk/NOTICE` belong to Eclipse Temurin (GPL-2.0 with
  Classpath Exception).
- `/usr/share/doc/*/copyright` belongs to the packages of Ubuntu.

Libraries with a choice of licenses including Apache-2.0 are used under Apache-2.0.

## Libraries under the LGPL and EPL

`graphhopper.jar` contains unmodified libraries under the GNU Lesser General Public License, among
them OSM-binary, Java CSV and Logback, and libraries under the Eclipse Public License, among them
Jersey, HK2 and the Jakarta APIs. Their source code is available at the websites in
`java/THIRD-PARTY.txt`, and as `-sources.jar` at [Maven Central](https://central.sonatype.com/) for
the listed versions.

You may modify and replace these libraries, and reverse engineer the software for debugging such
modifications. Either put your version before `/graphhopper/graphhopper.jar` in the classpath, or
build the image from its sources with a changed version.

## Source code of the base image

- Ubuntu: `apt-get source <package>`, or <https://launchpad.net/ubuntu>.
  `dpkg-query -W` lists the installed versions.
- Eclipse Temurin: <https://github.com/adoptium/temurin-build>, `/opt/java/openjdk/release` contains
  the version and the revision.

## Data

- Country borders, and the map data which you import: © OpenStreetMap contributors,
  [Open Database License](https://www.openstreetmap.org/copyright). Keep the attribution visible.
- `legal_default_speeds.json`: contributors of the OpenStreetMap wiki,
  [Default speed limits](https://wiki.openstreetmap.org/wiki/Default_speed_limits),
  [CC BY-SA 2.0](https://creativecommons.org/licenses/by-sa/2.0/), converted to JSON by
  [osm-legal-default-speeds](https://github.com/westnordost/osm-legal-default-speeds).
- Elevation data is not included. See `NOTICE.md` for the terms of the providers.
