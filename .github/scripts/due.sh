#!/usr/bin/env bash
# Says whether this run has something to sign: prints `needed=true` or `needed=false`.
#
#   due.sh PREVIOUS
#
# Only a scheduled run may stop, and only when main is the commit published last and that catalog is
# valid for more than 14 days. PREVIOUS is the directory published.sh filled; the registry tool
# has checked its signatures before (`build`).
set -euo pipefail

previous=${1:?}
needed=true
if [ "${GITHUB_EVENT_NAME:-}" = schedule ] && [ -f "$previous/store.json" ]; then
  last="$(jq -r '.commit // empty' "$previous/store.json")"
  left="$(( $(jq -e '.expiresAt | numbers' "$previous/catalog.json") - $(date +%s) ))"
  if [ "$last" = "${GITHUB_SHA:?}" ] && [ "$left" -gt $((14 * 86400)) ]; then
    needed=false
    printf '### Nothing to approve\n\nMain has not changed, and the catalog is valid for %s more days.\n' \
      "$((left / 86400))" >> "${GITHUB_STEP_SUMMARY:-/dev/stderr}"
  fi
fi
echo "needed=$needed"
