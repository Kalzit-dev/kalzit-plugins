#!/usr/bin/env bash
# Loads the catalog as published last (catalog.json and store.json, each with its .sig) into a
# new directory:
#
#   published.sh DIR
#
# Only a clear "not found" of the index means that nothing was published yet; then the directory
# stays empty. Any other failure ends the job: a build that does not know what is published could
# leave something of it out.
set -euo pipefail

site=${SITE_URL:-https://kalzit-dev.github.io/kalzit-plugins}
dir=${1:?usage: published.sh DIR}
mkdir -p "$dir"
answer="$(mktemp)"

for f in catalog.json catalog.json.sig store.json store.json.sig; do
  status="$(curl -sS --globoff --proto '=https' --max-redirs 0 --max-time 60 --max-filesize 4194304 \
    --retry 3 -o "$answer" -w '%{http_code}' "$site/$f")"
  case "$status" in
    200) cp "$answer" "$dir/$f" ;;
    404)
      if [ "$f" = catalog.json ]; then
        echo "nothing is published yet"
        exit 0
      fi
      echo "::error::$f is missing next to the published catalog"
      exit 1
      ;;
    *)
      echo "::error::$f answers $status"
      exit 1
      ;;
  esac
done
ls -l "$dir"
