#!/usr/bin/env bash
# Tests what the workflows tell the owner: the step of review.yml, taken from the file as it is,
# with a stand-in for `gh`, changes.sh on a small repository, and due.sh.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
export GITHUB_REPOSITORY=example/registry GITHUB_SERVER_URL=https://github.example

expect() { # what, file, line that must stand in it
  grep -qxF -e "$3" "$2" || { echo "FAIL $1: no line: $3"; cat "$2"; exit 1; }
  echo "ok   $1"
}
expect_not() { # what, file, text that must not stand in it
  if grep -qF -e "$3" "$2"; then echo "FAIL $1: found: $3"; cat "$2"; exit 1; fi
  echo "ok   $1"
}

# --- review.yml
python3 - "$here/../workflows/review.yml" > "$work/review.sh" <<'PY'
import sys, yaml
steps = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))["jobs"]["owner-attention"]["steps"]
assert len(steps) == 1 and "uses" not in steps[0], "the review checks nothing out"
print(steps[0]["run"])
PY
mkdir "$work/bin"
cat > "$work/bin/gh" <<'SH'
#!/usr/bin/env bash
case "$*" in
  *"/collaborators/someone/permission"*) echo "$ACCESS" ;;
  *"/pulls/1/files"*) jq -c '.[]' "$FILES" ;;
  *) echo "unexpected: gh $*" >&2; exit 1 ;;
esac
SH
chmod +x "$work/bin/gh"

review() { # name, total, files as JSON, access of the author of a fork (none: a branch of this repository)
  mkdir "$work/$1"
  printf '%s' "$3" > "$work/$1/input.json"
  local from=$GITHUB_REPOSITORY passed=0
  if [ -n "${4:-}" ]; then from=someone/registry; fi
  (cd "$work/$1" && FILES="$work/$1/input.json" NUMBER=1 TOTAL=$2 GITHUB_STEP_SUMMARY="$work/$1/summary" \
    FROM=$from AUTHOR=someone ACCESS="${4:-}" PATH="$work/bin:$PATH" bash "$work/review.sh" > log) || passed=$?
  echo "$passed" > "$work/$1/exit"
  touch "$work/$1/summary"
}

review plugin 2 '[{"filename":"plugins/io.github.a.b/plugin.toml"},{"filename":"plugins/io.github.a.b/screenshots/x.png"}]'
expect "a plugin's own files name the plugin" "$work/plugin/summary" '- `io.github.a.b`'
expect_not "and need no attention" "$work/plugin/summary" "attention"

review others 9 '[{"filename":"tools/registry/src/main.rs"},{"filename":".cargo/config.toml"},
  {"filename":"signer/a b.rs"},{"filename":"keys/schlüssel.pub"},{"filename":"plugins/a.b.c/x","previous_filename":"revocations.toml"},
  {"filename":"signer/x\n::error::y"},{"filename":"a`b"},{"filename":"plugins/README.md"},{"filename":"x\nplugins/a.b.c/y"}]'
for name in tools/registry/src/main.rs .cargo/config.toml 'signer/a?b.rs' 'keys/schl?ssel.pub' revocations.toml \
  'signer/x???error??y' 'a?b' plugins/README.md 'x?plugins/a.b.c/y'; do
  expect "listed: $name" "$work/others/summary" "- \`$name\`"
done
expect_not "a name starts no line of its own" "$work/others/log" "::error::"

review cut 3001 '[{"filename":"plugins/a.b.c/plugin.toml"}]'
expect "a cut-off list is named" "$work/cut/summary" "GitHub names 1 of 3001 files. Review every file."

expect "a branch of this repository passes" "$work/others/exit" 0
own='[{"filename":"plugins/a.b.c/plugin.toml"},{"filename":"publishers/me.pub"}]'
review fork 2 "$own" read
expect "a fork may change plugins and publishers" "$work/fork/exit" 0
review tools 1 '[{"filename":"tools/x"}]' read
expect "but nothing else" "$work/tools/exit" 1
expect "which is still listed" "$work/tools/summary" '- `tools/x`'
review moved 1 '[{"filename":"plugins/a.b.c/x","previous_filename":"keys/catalog.pub"}]' read
expect "nor move a file from there" "$work/moved/exit" 1
review line 1 '[{"filename":"x\nplugins/a.b.c/y"}]' read
expect "nor hide it in a name" "$work/line/exit" 1
review short 3 "$own" read
expect "an incomplete list of a fork fails" "$work/short/exit" 1
review maintainer 1 '[{"filename":"tools/x"}]' write
expect "the fork of someone with write access passes" "$work/maintainer/exit" 0

# --- changes.sh
git init -q -b main "$work/registry"
git_() { git -C "$work/registry" -c user.name=Test -c user.email=test@example.dev "$@"; }
mkdir -p "$work/registry/plugins/a.b.c" "$work/registry/signer" "$work/previous"
echo 1 > "$work/registry/plugins/a.b.c/plugin.toml"
echo 1 > "$work/registry/signer/main.rs"
git_ add -A && git_ commit -qm one
first="$(git_ rev-parse HEAD)"
echo 2 > "$work/registry/plugins/a.b.c/plugin.toml"
git_ mv signer/main.rs "signer/new ü.rs"
git_ add -A && git_ commit -qm two
printf '#!/usr/bin/env bash\necho "tool $*" >> %q\n' "$work/tool.log" > "$work/tool"
chmod +x "$work/tool"

changes() { # name
  GITHUB_STEP_SUMMARY="$work/$1.md" "$here/changes.sh" "$work/registry" "$work/previous" "$work/tool" "$work/new.json"
}
echo '{"plugins":[{"id":"a.b.c","version":"1.0.0"},{"id":"a.b.c","version":"1.1.0"},{"id":"d.e.f","version":"0.1.0"}]}' \
  > "$work/new.json"
changes first
expect "without a publication every file is listed" "$work/first.md" "### No earlier publication is known"
expect_not "but no plugin's own" "$work/first.md" "plugins/a.b.c"
expect "every version is new" "$work/first.md" '- `a.b.c 1.0.0`'

echo '{"plugins":[{"id":"a.b.c","version":"1.0.0"}]}' > "$work/previous/catalog.json"
sha="$(sha256sum "$work/previous/catalog.json" | cut -d' ' -f1)"
echo "{\"commit\":\"$first\",\"catalog\":{\"sha256\":\"$sha\"}}" > "$work/previous/store.json"
changes since
expect "the old name of a moved file" "$work/since.md" '- `signer/main.rs`'
expect "its new name, plainly" "$work/since.md" '- `signer/new???.rs`'
expect_not "a plugin's own file is not listed" "$work/since.md" "plugins/a.b.c"
expect "a new version is named" "$work/since.md" '- `a.b.c 1.1.0`'
expect "and a new plugin" "$work/since.md" '- `d.e.f 0.1.0`'
expect_not "a published version is not" "$work/since.md" "a.b.c 1.0.0"
link="Everything that changed: https://github.example/example/registry/compare/$first...$(git_ rev-parse HEAD)"
expect "the whole comparison is linked" "$work/since.md" "$link"
grep -q "check --root .* --base " "$work/tool.log" || { echo "FAIL the tool compares both"; exit 1; }

echo "{\"commit\":\"$first\",\"catalog\":{\"sha256\":\"other\"}}" > "$work/previous/store.json"
changes other
expect "store data of another catalog does not count" "$work/other.md" "### No earlier publication is known"

sha="$(sha256sum "$work/previous/catalog.json" | cut -d' ' -f1)"
echo "{\"commit\":\"$(git_ rev-parse HEAD)\",\"catalog\":{\"sha256\":\"$sha\"}}" > "$work/previous/store.json"
cp "$work/previous/catalog.json" "$work/new.json"
changes same
expect "nothing new" "$work/same.md" "None."
grep -q "^Everything that changed: " "$work/same.md" || { echo "FAIL the comparison is always linked"; exit 1; }

# --- due.sh
due() { # what, expected, event, commit published, days left
  mkdir -p "$work/due"
  echo "{\"commit\":\"$4\"}" > "$work/due/store.json"
  echo "{\"expiresAt\":$(( $(date +%s) + $5 * 86400 + 60 ))}" > "$work/due/catalog.json"
  GITHUB_EVENT_NAME=$3 GITHUB_SHA=aa GITHUB_STEP_SUMMARY="$work/due.md" "$here/due.sh" "$work/due" > "$work/due.out"
  expect "$1" "$work/due.out" "needed=$2"
}
due "an unchanged main needs no approval on schedule" false schedule aa 15
due "but it does with 13 days left" true schedule aa 13
due "and when main changed" true schedule bb 29
due "and after a merge" true push aa 29
due "and when started by hand" true workflow_dispatch aa 29
GITHUB_EVENT_NAME=schedule GITHUB_SHA=aa "$here/due.sh" "$work/nothing" > "$work/due.out"
expect "and before the first publication" "$work/due.out" "needed=true"
echo "all passed"
