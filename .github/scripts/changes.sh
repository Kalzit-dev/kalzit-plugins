#!/usr/bin/env bash
# Lists, in the job's summary, what changed since the last publication and needs the owner's eye
# before the new catalog is signed:
#
#   changes.sh REGISTRY PREVIOUS TOOL
#
# REGISTRY is a checkout with its history, PREVIOUS the directory published.sh filled, TOOL the
# registry tool. Every changed file outside plugins/<id>/ is listed; the tool adds what changed
# inside the published plugins (names, authors, sources, new publishers) and refuses a change that
# breaks the rules. The last publication's commit stands in its store.json. Without a known one,
# every file outside plugins/<id>/ is listed.
set -euo pipefail

registry=${1:?} previous=${2:?} tool=${3:?}
summary=${GITHUB_STEP_SUMMARY:-/dev/stdout}

# File names, each on its line, as plain text: anything but the usual characters becomes "?".
plain() { LC_ALL=C tr '\n\0' '?\n' | LC_ALL=C sed 's/[^A-Za-z0-9._/@+-]/?/g'; }
outside() { grep -Ev '^plugins/[a-z0-9.-]+/.' || true; }
bullets() { sed 's/.*/- `&`/'; }

last=""
if [ -f "$previous/store.json" ]; then
  sha="$(sha256sum "$previous/catalog.json" | cut -d' ' -f1)"
  last="$(jq -r --arg sha "$sha" 'select(.catalog.sha256 == $sha) | .commit // empty' "$previous/store.json")"
fi
if ! [[ "$last" =~ ^[0-9a-f]{40}$ ]] || ! git -C "$registry" merge-base --is-ancestor "$last" HEAD 2> /dev/null; then
  last=""
fi

if [ -n "$last" ]; then
  changed="$(git -C "$registry" diff -z --name-only --no-renames "$last" HEAD | plain | outside)"
  {
    echo "### Since the last publication (${last:0:12})"
    echo
    if [ -n "$changed" ]; then
      echo "Read these changes before you approve the signature:"
      echo
      printf '%s\n' "$changed" | bullets
      echo
      echo "${GITHUB_SERVER_URL:-}/${GITHUB_REPOSITORY:-}/compare/$last...$(git -C "$registry" rev-parse HEAD)"
    else
      echo "Nothing changed outside the plugins' own directories."
    fi
    echo
  } >> "$summary"
  base="$(mktemp -d)/base"
  git -C "$registry" worktree add --quiet --detach "$base" "$last"
  "$tool" check --root "$registry" --base "$base"
else
  {
    echo "### No earlier publication is known"
    echo
    echo "Read these files before you approve the signature:"
    echo
    git -C "$registry" ls-files -z | plain | outside | bullets
    echo
  } >> "$summary"
fi
