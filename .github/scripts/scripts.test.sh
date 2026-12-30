#!/usr/bin/env bash
# Tests what the workflows tell the owner: the step of review.yml, taken from the file as it is,
# with a stand-in for `gh`, and changes.sh on a small repository.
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
jq -c '.[]' "$FILES"
SH
chmod +x "$work/bin/gh"

review() { # name, total, files as JSON
  mkdir "$work/$1"
  printf '%s' "$3" > "$work/$1/input.json"
  (cd "$work/$1" && FILES="$work/$1/input.json" NUMBER=1 TOTAL=$2 GITHUB_STEP_SUMMARY="$work/$1/summary" \
    PATH="$work/bin:$PATH" bash "$work/review.sh" > log)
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
  GITHUB_STEP_SUMMARY="$work/$1.md" "$here/changes.sh" "$work/registry" "$work/previous" "$work/tool"
}
changes first
expect "without a publication every file is listed" "$work/first.md" "### No earlier publication is known"
expect_not "but no plugin's own" "$work/first.md" "a.b.c"

echo '{}' > "$work/previous/catalog.json"
sha="$(sha256sum "$work/previous/catalog.json" | cut -d' ' -f1)"
echo "{\"commit\":\"$first\",\"catalog\":{\"sha256\":\"$sha\"}}" > "$work/previous/store.json"
changes since
expect "the old name of a moved file" "$work/since.md" '- `signer/main.rs`'
expect "its new name, plainly" "$work/since.md" '- `signer/new???.rs`'
expect_not "a plugin's own change is not listed" "$work/since.md" "a.b.c"
grep -q "check --root .* --base " "$work/tool.log" || { echo "FAIL the tool compares both"; exit 1; }

echo "{\"commit\":\"$first\",\"catalog\":{\"sha256\":\"other\"}}" > "$work/previous/store.json"
changes other
expect "store data of another catalog does not count" "$work/other.md" "### No earlier publication is known"
echo "all passed"
