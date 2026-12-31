# Submitting a plugin

This repository is the registry of community plugins for
[Kalzit](https://github.com/Kalzit-dev/Kalzit). Every plugin in it is listed in the signed catalog
that Kalzit reads and in the plugin store on the Kalzit website. A plugin stays in your own
repository: the registry only points at its releases.

How a plugin gets in:

1. You build and sign a package in your own repository and attach it to a release there.
2. You open a pull request here with a small manifest that points at that release.
3. CI downloads the package and checks it: its SHA-256 and size, its signature with your
   publisher key, its manifest, and that the permissions you list are exactly the ones the package
   declares. CI never runs plugin code.
4. The owner reviews the pull request. Merging it publishes the plugin: the catalog is built,
   signed in a protected environment after the owner's approval, and published.

## Before you start

- Read [docs/plugins/authoring.md](https://github.com/Kalzit-dev/Kalzit/blob/main/docs/plugins/authoring.md)
  in the Kalzit repository: how to write a data source or panel plugin and how to package it with
  `kalzit-plugin`.
- Pick an id in reverse domain notation of a domain or account you control, such as
  `io.github.yourname.redis`. Ids under `io.kalzit.` and `dev.kalzit.` belong to Kalzit.
- Install the packaging tool of the Kalzit version you build for (needs Rust):
  `cargo install --locked --git https://github.com/Kalzit-dev/Kalzit --tag v0.9.0 kalzit-plugin-tool`.
- Create your publisher key once and keep the private half secret:
  `kalzit-plugin keygen --out publisher.key` (it prints the public key). Sign every package with
  it: `kalzit-plugin package ... --key-file publisher.key`, and check the result with `kalzit-plugin verify --package <zip> --public-key <your public key>`. Store the private key like any release
  secret, for example in a protected environment of your repository.

## What the pull request contains

```text
plugins/<id>/plugin.toml            the manifest below
plugins/<id>/screenshots/<file>     optional, up to 8 png, webp or jpg files of at most 1 MiB
publishers/<name>.pub               your public key, once: one line, base64 (44 characters)
publishers/<name>.toml              once: the names your plugins may show as author
```

`publishers/<name>.toml`:

```toml
authors = ["Your Name"]
```

`plugins/<id>/plugin.toml`:

```toml
id = "io.github.yourname.redis"      # equals the directory name and the package's id
name = "Redis"                       # equals the package's name, at most 64 characters
kind = "datasource"                  # datasource or panel, as in the package
category = "databases"               # databases, metrics-and-logs, cloud-and-saas, files-and-apis, visualization,
                                     # charts, maps, tables-and-text, utilities
publisher = "yourname"               # publishers/yourname.pub
author = "Your Name"                 # shown as the publisher; one of the authors in publishers/yourname.toml
source = "https://github.com/yourname/kalzit-redis"   # the repository the release assets belong to
license = "MIT"
homepage = "https://github.com/yourname/kalzit-redis#readme"   # optional

[description]                        # one line each, at most 280 characters
en = "Keys and streams of Redis as frames."
de = "Schlüssel und Streams aus Redis als Tabellen."             # optional

[[screenshots]]                      # optional
file = "screenshots/query.webp"
alt = { en = "A query of a Redis stream in Explore.", de = "Eine Abfrage eines Redis-Streams in Explore." }

[[versions]]                         # oldest first; add new versions at the end
version = "1.0.0"                    # equals the package's version
released = "2026-11-01"
# A release asset of `source`: the address starts with <source>/releases/download/.
url = "https://github.com/yourname/kalzit-redis/releases/download/v1.0.0/io.github.yourname.redis-1.0.0.zip"
sha256 = "<64 lowercase hex digits of the package file>"
size = 1840000                       # the package file's size in bytes
key_id = "<16 hex digits>"           # the key id of your publisher key, as kalzit-plugin keygen prints it
# The network targets this version declares, in the words Kalzit's catalog uses: "host:port" for a
# fixed host, "*:port" for a host from the settings with a default port, "*" for any other target
# from the settings. Exactly the package's targets, lowercase; a new version may change them.
# Panels have none: they run in a sandboxed frame without network access.
network = ["*:6379"]
```

Compute the hash and size of the package file with `sha256sum` and `stat -c %s` (or
`Get-FileHash` and `(Get-Item file).Length` on Windows).

## What CI checks

- The manifest's schema and texts, the category, unique ids, that the author belongs to the
  publisher, that every `url` is a release asset of `source`, and that nothing in the plugin's
  directory is unlisted or a link.
- Every version that is new: the package downloaded from `url` has exactly `size` bytes and `sha256`, is a
  valid Kalzit package (paths, files and hashes as Kalzit checks them), is signed with your
  publisher key, and its id, version, kind and name match the entry. The listed network targets
  must equal the package's targets, and fixed hosts must not be private or loopback addresses,
  which Kalzit refuses. A panel bundle must be one Kalzit can serve.
- Against main: published versions never change and new versions are higher than all published
  ones; a published key, publisher, kind or revocation never changes, and a published plugin is
  not removed. A rotation entry in `keys/rotations.toml` comes only with the key change it
  records. (Only while the registry has no catalog key yet, and so has published nothing, a
  listed version may still be corrected; that is flagged for the owner.) Every `url` has no query, fragment, `.` or `..` segment (also percent-encoded), and an
  author name belongs to one publisher only.
- The catalog built from the registry is one Kalzit takes. A preview of it is attached to the CI
  run as the artifact `catalog-preview` (unsigned).

- Nothing but the registry's own files and directories stands at the top of the repository.

**Owner attention.** The Review workflow runs on every pull request from main's own workflow file
(`pull_request_target`). It checks nothing out and builds nothing: it reads the list of changed files
through GitHub's API and lists, in the run summary, every file outside `plugins/<id>/` (a renamed one
with both names) and the plugins the pull request touches. The `registry` check of CI flags changes of
the name, author, source or homepage of a published plugin, new publishers, changed author lists and
key rotations.

Without write access to this repository you can change files in `plugins/` and `publishers/` only; the
check fails otherwise. For anything else open an issue. A change the owner wants goes into a branch of
this repository first.

The registry has a single maintainer, so code owner reviews are not required (nobody could
approve the owner's own pull requests). This list and the owner's review of every pull request before
merging take their place; CODEOWNERS still requests that review.

Packages are checked once. A version is downloaded and checked when it is new: not listed with
the same address, hash, size, key, name and network targets in the catalog published last (whose
signature is checked with the catalog key first). Versions it lists keep their recorded SHA-256
and size and are not downloaded again, and revoked versions are never downloaded. The trade-off:
a release asset that is deleted or replaced after its version was published no longer stops
every publish (and so cannot let the catalog expire), but the registry does not notice it either.
That stays safe, because Kalzit checks the SHA-256 and the signature of every package it downloads
from the catalog and refuses one that differs; such a version simply fails to install until it is
revoked. A version that is changed in the registry is checked again.

A new catalog never goes back behind the published one: the build refuses an index that lacks one of
its versions or revocations or whose sequence is not higher. Only the current head of main is
published.

To check locally before you open the pull request (needs Rust):

```sh
cargo build --release --manifest-path tools/registry/Cargo.toml
tools/registry/target/release/kalzit-registry fetch-list   # without --previous: every version that is not revoked
# download each listed package into ../kalzit-packages/<sha256>, then:
tools/registry/target/release/kalzit-registry check --packages ../kalzit-packages
```

## Updates, key changes and revocations

- A new version: add a `[[versions]]` entry at the end in a new pull request.
- Plugins stay bound to the key that signed them (Kalzit refuses an update signed by another key).
  A key change needs a hand-over signed by the old key; open an issue first.
- A version with a vulnerability, or every version after a leaked key, is withdrawn in
  `revocations.toml`. Kalzit refuses to install revoked versions from the catalog and shows the
  revocation on installed plugins. Report security problems privately to the owner.

## Catalog key (owner)

The catalog is signed with an Ed25519 key of its own, which exists only in the `catalog-signing`
environment of this repository. Only the owner creates and handles it.

1. Create the key on a trusted machine: an Ed25519 key whose 32 secret bytes, in base64, become the
   environment secret `KALZIT_CATALOG_SIGNING_KEY`. `openssl genpkey -algorithm ed25519` makes
   one (the last 32 bytes of its DER form), and so does Kalzit's `kalzit-sign keygen`. Never let
   it pass through a chat, a log or an unencrypted file.
2. Keep one encrypted backup offline, with its passphrase somewhere else. Without a backup, a lost
   secret means a rotation (below).
3. Add the public key (32 bytes in base64, one line) as `keys/catalog.pub` in a pull request. The
   signing job refuses a secret that does not belong to this key.
4. After the merge, read the summary of the waiting run of the Publish workflow (its `build` job lists
   the new versions and what else changed since the last publication) and approve it. The catalog is then at
   `https://kalzit-dev.github.io/kalzit-plugins/catalog.json`.
5. The Kalzit website shows a catalog only when it is signed with the key pinned there
   (`src/config/store-pin.ts` in its repository). Pin it now, and again after a rotation.

The index is valid for 30 days. The workflow runs every Monday and after each merge, and waits for the
owner's approval; a newer run replaces one that still waits. A Monday run ends by itself when nothing
was merged since the last publication and the catalog is valid for more than 14 days. The Catalog expiry workflow
fails, and so sends a mail, when fewer than 10 days remain. Without an approval for 30 days, Kalzit
offers nothing from the catalog until the next one. GitHub turns scheduled workflows off after 60 days
without activity in the repository and sends a mail before; turn them on again under Actions.

To read the catalog in Kalzit 0.9.0: **Administration** > **Server** > **Plugins** > **Signature and
trust**, **Add key** with this public key (compare the key id), then **Allow for the catalog…**. On
the **Catalog** tab enter the address above and turn on **Use the catalog**. Kalzit's own plugins
(`dev.kalzit.*`) are signed with Kalzit's built-in plugin key; a community plugin installs once
its publisher key from `publishers/` is trusted the same way, without allowing it for the catalog.

The catalog key signs the list and the store data of the website only; no plugin is ever signed with it. Later versions of Kalzit have the
public key built in and need no key step. They never count it for plugins, also where it was added by
hand for 0.9.0; the entry can then be removed.

Once `keys/catalog.pub` exists, CI refuses a pull request that changes or removes it, with one
exception, a rotation (after a suspected leak, or on schedule):

1. Create the new key as above and store it as `KALZIT_CATALOG_SIGNING_KEY` (this replaces the
   old secret; publishing pauses until step 2 is merged).
2. In one pull request, replace `keys/catalog.pub` with the new public key and append to
   `keys/rotations.toml`:

   ```toml
   [[rotation]]
   from = "<old public key, base64>"
   to = "<new public key, base64>"
   date = "2026-11-01"
   reason = "Scheduled rotation."
   ```

   CI accepts the change only with exactly this new entry and marks it for the owner. Recorded
   rotations are never changed or removed, and no entry is added without a key change. The old
   key is still accepted for the published catalog (as the record of checked packages) only for an
   index published before the end of the rotation's `date`; after that, an index signed with it
   counts as no record, and every version is checked again.
3. In Kalzit, change `COMPILED_CATALOG_KEYS` (`server/src/plugins/catalog.rs`). On a planned rotation
   the old key stays next to the new one until servers have updated. After a leak only the new key
   stays, and the old one moves to `RETIRED_CATALOG_KEYS` at once, so it counts for nothing any more.
4. Every Kalzit that reads the catalog has pinned the old key for its address: administrators confirm
   the key change when Kalzit refreshes the catalog. On 0.9.0 they first add and allow the new key
   and, after a leak, remove the old one. Later versions know the new key with their update; after a
   leak, administrators turn the catalog off until they have updated.
