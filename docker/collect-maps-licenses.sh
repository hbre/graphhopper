#!/usr/bin/env bash
# Collects the license texts of the JavaScript libraries of GraphHopper Maps, because the published
# bundle does not contain them. Uses the dependencies of the exact revision of the bundle.
#
# Usage: collect-maps-licenses.sh <directory with sources of graphhopper-maps> <additional texts> <target>
set -euo pipefail
shopt -s nullglob nocaseglob

sources="$1" additional="$2" target="$3"
mkdir -p "$target/graphhopper-maps"
cp "$sources/LICENSE.txt" "$sources/NOTICE.md" "$target/graphhopper-maps/"
cd "$sources"
npm ci --omit=dev --ignore-scripts --no-audit --no-fund --loglevel=error

missing=0
while IFS=$'\t' read -r directory name version license website; do
  echo "$name $version ($license) $website" >>"$target/THIRD-PARTY.unsorted"
  file="${name//\//__}"
  output="$target/$file-$version"
  texts=("$directory"/licen[sc]e* "$directory"/copying* "$directory"/notice*)
  if [ -e "$additional/$file.txt" ]; then
    mkdir -p "$output"
    cp "$additional/$file.txt" "$output/LICENSE.txt"
  elif [ "${#texts[@]}" != 0 ]; then
    mkdir -p "$output"
    cp "${texts[@]}" "$output/"
  elif [ "$license" != Apache-2.0 ]; then
    echo "No license text for $name $version: $license" >&2
    missing=1
  fi
done < <(node -e '
  const {packages} = require("./package-lock.json");
  for (const [directory, entry] of Object.entries(packages)) {
    if (!directory || entry.dev || !require("fs").existsSync(directory + "/package.json")) continue;
    const {name, version, license} = JSON.parse(require("fs").readFileSync(directory + "/package.json"));
    console.log([directory, name, version, license ?? "see license text",
      // Some dependencies are repositories of GitHub instead of packages of npm
      entry.resolved?.startsWith("git") ? entry.resolved.replace(/^.*github\.com[/:]/, "https://github.com/").replace(/(\.git)?#/, "/tree/")
        : "https://www.npmjs.com/package/" + name].join("\t"));
  }')
sort -u "$target/THIRD-PARTY.unsorted" >"$target/THIRD-PARTY.txt"
rm "$target/THIRD-PARTY.unsorted"
[ -s "$target/THIRD-PARTY.txt" ] || missing=1

exit "$missing"
