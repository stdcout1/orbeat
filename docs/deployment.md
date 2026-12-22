# Publish Orbeat

`dev` runs checks. Merge a tested revision to `main` to run the release
workflow. A push to the game alone does **not** have to change the live server.

## Download a desktop release

Each push to `main` builds the commit at its tip. After the Linux and Windows
boot checks pass, the workflow publishes both x86-64 archives and
`SHA256SUMS` on [GitHub Releases](https://github.com/stdcout1/orbeat/releases).
The tag is `main-` followed by the first 12 characters of the commit ID.
Download the archives and `SHA256SUMS` into the same directory.
Run `sha256sum --check SHA256SUMS` before extracting them.

Rerun a failed release job on the same push to finish a draft. A rerun
leaves published files alone. A build that finishes after a newer push
does not mark its release as latest. Manual runs do not create releases.
Desktop publication is independent of web deployment.

## First deployment

1. Create an **A** record for **orbeat.nasirk.ca** pointing at the same
   public IPv4 address as **mc.nasirk.ca**. Use DNS-only mode for the first
   deployment. Do not include a URL, path or port. Don't add AAAA unless that
   address serves the same host. Check both records with
   `dig +short A orbeat.nasirk.ca` and `dig +short A mc.nasirk.ca`.
2. In GitHub Actions, open a successful **Orbeat** run on main. Download
   `desktop-x86_64` for Windows and portable glibc Linux, including
   `SHA256SUMS`, or `web` for the static site. The Windows job launches the
   actual executable. The Linux job also launches each data pack on Linux.
   The separate NixOS desktop package is available with `nix run .`.
3. Review the server change that adds the Orbeat flake input, module and
   lock file. Check that the locked revision is the tested main revision.
   **Merging to server master triggers the existing system deployment.**
   Wait for DNS and approval before merging. No manual copy of the web
   archive is necessary.
4. Check **Deploy server** in the server repository. Confirm HTTPS, ACME,
   and `systemctl status orbeat`. In two browser profiles, host and join a
   race on Dawnline. Then repeat with a shareable import to exercise both
   WebSocket paths.

Only ports 80 and 443 need public access. Nginx serves the Nix web output at
`/` and proxies `/race` (control) and `/race/file` (private transfers)
to the same process on loopback port 8787. Don't put the room service behind
independent replicas. Rooms, queues and temporary files aren't shared across
processes. Restarting the service ends active races.

```sh
curl -fsSI -H 'Accept-Encoding: br' https://orbeat.nasirk.ca/index.wasm
curl -fsSI https://orbeat.nasirk.ca/
```

Expect status 200, `application/wasm`, Brotli on the first response, and
`Cross-Origin-Opener-Policy: same-origin` plus
`Cross-Origin-Embedder-Policy: require-corp`. Check `crossOriginIsolated` in
the browser. Don't cache fixed filenames across releases without revalidation.
The browser uses the page origin. Desktop builds default to
`wss://orbeat.nasirk.ca/race`. For a local test:

```sh
nix run .#race-server -- --host 127.0.0.1 --port 8787
# In each of two other terminals:
nix run . -- -- --server=ws://127.0.0.1:8787/race
```

## Optional community library

Roll out the server and clients together. The Flow chart, boost and miss rules use
`race5:` course keys. Don't mix releases in a room. The server derives current
keys from each stored offer's verified manifest digest and map ID on read.
Existing libraries need no migration or re-upload.

By default the server returns 404 on `/race/library`. To try it locally,
replace the server command above with:

```sh
nix run .#race-server -- --host 127.0.0.1 --port 8787 --library "$(mktemp -d)"
```

For a persistent service, pass `--library /var/lib/orbeat` and give only
the service user write access. On NixOS, `StateDirectory = "orbeat";` and
`StateDirectoryMode = "0700";` in `serviceConfig` create this directory.
Keep it outside the static web root. Add an exact WebSocket location for
`/race/library`, mirroring `/race/file` with the same upstream, origin
checks, 90-second timeouts and no proxy buffering. Updating only the game
flake won't add this location or enable storage.

The server stores ZIPs and chart indexes in `library.sqlite3`. Allow for
4 GiB of payloads plus SQLite overhead, journals and up to 160 MiB of
temporary uploads. At 512 entries, 16 versions of one WAV or the storage
limit, new entries that exceed a quota fail rather than evicting old maps.
Back up the database with SQLite's backup API or stop the process first.

**This is a shared, unauthenticated library.** A permission click is not a
rights check. Before opening it to the Internet, decide who handles abuse,
rate limits, storage monitoring and removal requests. There is no in-game
unpublish action. Turning off the route doesn't recall downloaded copies.

Verify with a disposable library and an original test song. Keep it private
and check that the library is empty. Reimport, share, restart the server and
download in another profile. Repeating the upload must not add a second row.
The [browser checks](../tools/web/README.md) cover the two-profile flow.

## Enable automation after the first rollout

Use **Settings → Secrets and variables → Actions** in the game repository.
Leave both variables unset for build-only mode. Set secrets before enabling the
matching variable. Never store credentials in the repo or in build artifacts.

| Variable | Required repository secret | Effect on main |
| --- | --- | --- |
| `ORBEAT_CACHE=true` | `CACHIX_AUTH_TOKEN` with write access to `nasirserver` | Substitute from the server cache. Push the web template, web export and race service closures, not desktop archives. |
| `ORBEAT_DEPLOY=true` | `DEPLOY_PAT`, a fine-grained token limited to the server repo with Contents read/write | After Windows and web succeed, update only the server's Orbeat input and push the lock to server master. That starts its existing rebuild and deploy. |

The server builder must trust the same cache and key. A cold web-template
build compiles Godot from source. A cache miss is allowed to build locally.
A server secret is not automatically available to the game repository.
Protect main and review workflow changes before enabling either switch.
The deploy token can modify the server repo. Do not grant it access to
other repos. If server branch rules reject direct pushes, leave deployment
off and review a server lock update by hand.

The workflow rejects stale releases and mismatched server output paths.
A manual run on dev builds artifacts but cannot publish to Cachix or deploy.
A manual run on **main** can do both when enabled.

## Rollback

Disable `ORBEAT_DEPLOY` first. Revert the server lock bump to the last
working revision in the server repo and review the diff before pushing to
master. For an initial rollout, revert the input, import and module together.
Check the server deployment and both socket paths again. Avoid switching
during a race.
