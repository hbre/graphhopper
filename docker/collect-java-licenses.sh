#!/usr/bin/env bash
# Collects the license texts and notices of the Java libraries, because only some of them remain in
# the shaded jar. Libraries without a text need one in the directory of additional texts, unless
# their license is one of those in licenses/common, which do not contain an individual copyright.
#
# Usage: collect-java-licenses.sh <directory with jars> <list of licenses> <additional texts> <target>
set -euo pipefail
shopt -s nullglob

jars="$(realpath "$1")" list="$2" additional="$3" target="$4"
mkdir -p "$target"
cp "$list" "$target/THIRD-PARTY.txt"
missing=0

for jar in "$jars"/*.jar; do
  file=$(basename "$jar" .jar)
  # name-1.2.3 -> name
  name=$(sed -E 's/-[0-9][^-]*(-.*)?$//' <<<"$file")
  mapfile -t texts < <(jar tf "$jar" | grep -iE '(^|/)(licen[sc]e|notice|copying|copyright|unlicense|al2\.0|lgpl2\.1)[^/]*$' | grep -v '\.class$' || true)
  if [ "${#texts[@]}" != 0 ]; then
    directory=$(mktemp -d)
    (cd "$directory" && jar xf "$jar" "${texts[@]}")
    mkdir -p "$target/$file"
    for text in "${texts[@]}"; do
      # The path is part of the name, because a jar may contain several texts
      cp "$directory/$text" "$target/$file/$(sed -E 's#^META-INF/##; s#/#_#g' <<<"$text")"
    done
    rm -rf "$directory"
  fi
  if [ -e "$additional/$name.txt" ]; then
    mkdir -p "$target/$file"
    cp "$additional/$name.txt" "$target/$file/LICENSE.txt"
  elif [ "${#texts[@]}" = 0 ]; then
    # Libraries of Kotlin are listed without their platform
    line=$(grep -E ":(${name}|${name%-jvm}):" "$list" || true)
    if ! grep -qiE 'apache|eclipse|EPL|LGPL|lesser' <<<"$line"; then
      echo "No license text for $file: ${line:-not in the list of licenses}" >&2
      missing=1
    fi
  fi
done

exit "$missing"
