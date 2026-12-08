# Plan 020: Packaging and release

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. The one sharp edge is the root helper's unit: the
  package must ship it and must not enable it.
- **Depends on**: 001 to 005 (a first package is possible after M2; it
  is updated as tabs land)
- **Category**: packaging
- **Planned at**: 2026-11-13, from the owner: "packaging for Arch"
- **State**: IN PROGRESS (2026-12-08). Two phases (below). Phase 1, the
  `mirqab-git` package, is built; phase 2, the tagged release, is not.

## Phases

| Phase | What | State |
|-------|------|-------|
| 1 | `dist/PKGBUILD-git`, `dist/mirqab.install`, `tests/test-packaging.sh`, the README's install, update and removal steps | built (below) |
| 2 | `dist/PKGBUILD` for a tag, `dist/deps.toml` and its lookup in `mirqab status`, `tools/release.sh`, `release.yml` and its `package` job, `CHANGELOG.md`, `docs/release.md` | planned |

The owner asked for phase 1 first (2026-12-08), so that mirqab installs
through pacman on a freshly installed machine instead of as copies in
`~/.local/bin`.

## Phase 1 as built (2026-12-08)

The package ships what `main` has today, not the whole table under
"What the package installs":

- **Two binaries.** `mirqab-fand` is still a stub
  (`crates/mirqab-fand/src/main.rs:1`), and its system unit and the
  `helper-enable` and `helper-disable` scripts do not exist yet. They join
  the package with plan 015, and so does `pre_remove`, which has no helper
  to stop until then. `cities.json` and `landmask.json` (plans 016, 017)
  and `report.schema.json` (plan 019) join with their plans.
  `config.schema.json` is shipped under `/usr/share/mirqab/` for editors
  that check `config.json` against it. The binaries do not read it; only
  tests do (`crates/mirqab-core/src/config.rs:511`, inside the test module
  that starts at line 305).
- **`depends` is what the binaries link**, read with `readelf -d` on the
  release build, plus the glyph font and the icon theme the icons go
  into: `glibc`, `glib2`, `graphene`, `gtk4>=1:4.16`,
  `gtk4-layer-shell>=1.0`, `hicolor-icon-theme`, `libadwaita>=1:1.6`,
  `libgcc`, `pango`, `sqlite`, `ttf-nerd-fonts-symbols`. `libgcc_s` is
  `libgcc`'s (`pacman -Qo`), and `gtk4` itself depends on `libgcc`;
  `gcc-libs` now pulls in every GCC runtime. `gtk4` and
  `libadwaita` carry epoch 1 in Arch (`gtk4 1:4.24.1-1` above), so the
  floors name it. The layer-shell floor is its `-sys` crate's
  `system-deps` version without the `v1_3` feature. `python` is in
  `checkdepends`: `crates/mirqab/tests/cli.rs:664` runs `python3`.
- **x86_64 only.** No aarch64 build was tried.
  `curl`, `polkit`, `tzdata` and `libpulse` are left out until a tab uses
  them: nothing links or runs them today. `tests/test-packaging.sh` maps
  every library the debug build links (the same set as the release build
  today) to its package and fails on one it does not know, so a new link
  (`libpulse` with plan 014) cannot be missed. It also runs `prepare()`,
  `build()` and `check()` with `cargo` recording its arguments, and
  checks the three cargo command lines.
- **One `optdepends`**: `nvidia-utils`, for `nvidia-smi`
  (`crates/mirqab-core/src/samplers/system/mod.rs:262`). Nothing else the
  built tabs run is optional on Arch (`systemctl`, `pacman`).
- **`dist/deps.toml` waits for phase 2.** With one optional dependency,
  a generated list and a lookup in `mirqab status` have nothing to report.
  The test above keeps `depends` honest in the meantime.
- **`dist/PKGBUILD` waits for phase 2.** No tag exists, so it has no
  tarball to checksum. `tools/release.sh` writes both.
- **`pkgver()`** gives `r<count>.g<hash>` before the first tag and
  `<tag>.r<n>.g<hash>` after it. A version that starts with `r` sorts
  below a numbered one, so the first tagged build is an upgrade
  (https://wiki.archlinux.org/title/VCS_package_guidelines). The test
  checks both forms and their order with `vercmp`.
- **The scriptlet** enables nothing. `post_install` prints
  `systemctl --user enable --now mirqab.socket mirqab.service`, the
  README's command, not the socket alone as "What the package installs"
  says: the service is wanted by `default.target` so history is kept from
  login (`dist/mirqab.service:16`), and the socket alone would start the
  daemon only on a first client. `post_upgrade` says to restart the
  daemon, which keeps running the old binary, and to reopen an open
  window. `post_remove` says how to
  stop a daemon that is still running and that the user's state stays.
  Both are additions to the plan's one message.
- **Completions** come from `mirqab completions <shell>` in `build()`,
  which already exists (`crates/mirqab/src/main.rs:130`), so checklist
  step 4 needs no new file.

## Problem

Install with one command on Arch and its derivatives, update through
pacman, remove cleanly. The source is public at
`github.com/t1nk333r/mirqab` (owner, 2026-11-13); publishing a package
to the AUR is still the owner's step.

## Linux data sources

| Fact | Evidence |
|------|----------|
| The development machine is an Arch derivative | `/etc/os-release` reports `ID=omarchy`, `ID_LIKE=arch` **[machine]**. All testing happens on it (owner, 2026-11-13), so the package is described as for Arch-based systems; no other derivative is claimed as tested |
| The toolkit is packaged | `gtk4 1:4.24.1-1`, `libadwaita 1:1.10.0-1`, `gtk4-layer-shell 1.3.0-1` installed, all from `extra` **[machine]**; the crates need GTK 4.16 and libadwaita 1.6 or later (architecture §2.2) |
| Gate tools are packaged | `extra` has `cargo-deny 0.20.2-1`, `gitleaks 8.30.1-1`, `namcap 3.6.0-3` **[machine]** (`pacman -Si`) |
| The glyph font is packaged | `extra/ttf-nerd-fonts-symbols` 3.5.1-1 **[machine]** |
| `namcap` is not installed here | **[machine]**; it runs in CI's container |
| Rust packaging rules | https://wiki.archlinux.org/title/Rust_package_guidelines (`cargo fetch --locked` in `prepare()`, `--frozen --release` in `build()`, `cargo test --frozen` in `check()`) |
| User units location | `/usr/lib/systemd/user/` (https://www.freedesktop.org/software/systemd/man/systemd.unit.html) |
| PKGBUILD conventions | https://wiki.archlinux.org/title/PKGBUILD, https://wiki.archlinux.org/title/Arch_package_guidelines |

## Not possible on Linux

Not applicable. Out of scope by choice until the owner asks: Debian and
Fedora packages, Flatpak (the sandbox hides `/proc`, `/sys` and the
system bus this app is made of), Nix, an AppImage, a self-updater.

## Design

### What the package installs

| Path | What |
|------|------|
| `/usr/bin/mirqab` | Daemon, CLI, MCP server |
| `/usr/bin/mirqab-fand` | The root helper binary |
| `/usr/bin/mirqab-ui` | The GTK4 interface (started by `mirqab-ui.service`; not meant to be run by hand) |
| `/usr/share/mirqab/{config.schema.json,report.schema.json,cities.json,landmask.json}` | Data |
| `/usr/lib/systemd/user/{mirqab.socket,mirqab.service,mirqab-ui.service}` | User units |
| `/usr/lib/systemd/system/mirqab-fand.service` | The helper's unit, **not enabled** |
| `/usr/lib/mirqab/{helper-enable,helper-disable}` | The two fixed scripts `pkexec` runs |
| `/usr/share/applications/mirqab.desktop` | Launcher entry (`Exec=mirqab open --window`) |
| `/usr/share/icons/hicolor/scalable/apps/mirqab.svg` | Icon (drawn for this project; `dist/icons/mirqab.svg`, plan 021) |
| `/usr/share/icons/hicolor/symbolic/apps/mirqab-symbolic.svg` | Symbolic icon for GTK (`dist/icons/mirqab-symbolic.svg`) |
| `/usr/share/licenses/mirqab/{LICENSE,NOTICE.md}` | Licence and attributions |
| `/usr/share/doc/mirqab/` | README, `docs/helper.md`, bar and keybinding examples |
| Shell completions | bash, zsh, fish, generated by `mirqab completions <shell>` at build time |

Nothing under `/etc`. No `.install` scriptlet enables anything; the
post-install message is three lines: how to start
(`systemctl --user enable --now mirqab.socket`), how to open
(`mirqab open`), and that fan control is off until
`mirqab helper enable`.

`pre_remove` in the `.install` file: if `mirqab-fand.service` is active,
stop it (its stop path returns fans to automatic). It does not touch
`/etc/mirqab` (pacman did not create it); `mirqab helper disable` is the
documented clean-up, and the uninstall section of the README says so.

### Dependencies

`depends`: `gtk4>=4.16`, `libadwaita>=1.6`, `gtk4-layer-shell`, `sqlite`,
`curl`, `ttf-nerd-fonts-symbols`, `polkit`, `tzdata`, `libpulse`. (`gtk4`
already depends on `adwaita-icon-theme` and `librsvg` **[machine]**.)
`optdepends`, each with its reason: `pipewire-pulse` and `wireplumber`
(the Volume tab),
`bluez`, `udisks2`, `upower`, `networkmanager`, `iw`, `bolt`, `docker`,
`avahi`, `geoclue`, `lm_sensors`, `fwupd`, `qrencode`.
`makedepends`: `cargo`, `pkgconf`, `git` (for `-git`). `libpulse` is in
`depends` because the Volume page links it (owner, 2026-11-13: a hard
dependency).

The lists are generated from one table in `dist/deps.toml`, which
`mirqab status` also reads to say which package provides a missing
capability, so the two cannot drift; a test checks the PKGBUILD against
it.

### Two PKGBUILDs

- `dist/PKGBUILD`: builds a tagged release from the tarball, with
  checksums.
- `dist/PKGBUILD-git`: `mirqab-git`, `pkgver()` from `git describe`,
  `provides=(mirqab)`, `conflicts=(mirqab)`.

Both build with `--frozen`, never fetch in `build()`, and run only the
Rust tests that need no display in `check()` (`cargo test --frozen
--workspace --exclude mirqab-ui`; the widget and shell suites need
Broadway and are CI's job).

### Versioning and release

- Semantic versions; `0.x` until the owner calls it 1.0. The protocol
  version in the `hello` frame is separate and bumps only on a breaking
  change.
- `CHANGELOG.md`, one section per version, written from merged plan
  titles.
- `tools/release.sh <version> [--dry-run]`: checks a clean tree on
  `main`, the gates, that `Cargo.toml`, the PKGBUILD and the changelog
  agree, then creates the tag locally. It **does not push**; pushing a
  tag is the owner's step. Dry-run prints the steps.
- CI on a tag: `.github/workflows/release.yml`, the second and last
  workflow file (plan 001 adds `ci.yml`). Job `package`, which also runs
  on pull requests that touch `dist/`; it is not a required check. It
  builds in an `archlinux:latest` container, `makepkg`,
  `namcap` on the PKGBUILD and the built package, the full test suite,
  `tools/bench-idle.sh`, then attach the source tarball and its
  checksum to the release. No binary packages are published unless the
  owner asks.
- Reproducibility: `SOURCE_DATE_EPOCH` honoured; `Cargo.lock` committed;
  `cargo vendor` is not used.

### AUR

Owner steps, listed in `docs/release.md`, not automated: create the AUR
repositories `mirqab` and `mirqab-git`, copy the PKGBUILD and a generated
`.SRCINFO`, push with the owner's AUR key. No key or token is stored in
this repository or its CI.

### Desktop integration examples (docs only, nothing installed into the
user's config)

- Hyprland: a bind for `mirqab toggle`, and a window rule for the
  popover.
- Waybar: `contrib/waybar/` module examples for `mirqab bar <item>
  --watch`.
- haseen: `contrib/haseen/mirqab.bar/`, installed by the owner with
  `haseen plugin install`; this package never writes into another
  project's directories.

## Rejected

- **Enabling the user socket from the package.** Packages do not enable
  user units for people; one printed line does.
- **Enabling the helper from the package.** The owner's rule: opt-in.
- **Flatpak.** See above.
- **Binary releases on GitHub.** An unsigned binary of a tool with a
  root helper is a poor habit; build from source through the PKGBUILD.
- **A `-bin` AUR package.** Same reason.
- **cargo-dist, cargo-release.** More tooling than one script.
- **A self-updater.** pacman.

## Tests and fixtures

| Test | Checks |
|------|--------|
| `tests/test-packaging.sh` | `bash -n` on both PKGBUILDs; `depends` and `optdepends` equal `dist/deps.toml`; the file list in `package()` covers every path in the table above; no `systemctl enable` anywhere under `dist/` except inside `helper-enable` |
| same | Every unit passes `systemd-analyze verify` (when available; skipped with a message otherwise) |
| same | `mirqab.desktop` passes `desktop-file-validate` (when available) |
| `tests/test-release.sh` | `tools/release.sh --dry-run` on a fixture repository: refuses a dirty tree, a wrong branch, a version mismatch; creates no tag in dry-run; contains no `git push` |
| CI job `package` (tags and changes under `dist/`) | `makepkg` in a clean container as an unprivileged user; `namcap`; install the package; `mirqab status` runs; the helper unit is installed and `systemctl is-enabled` says disabled; remove the package and check nothing is left outside the user's own state |

## Acceptance

1. `makepkg -si` from `dist/` on a clean Arch system gives a working
   `mirqab open` after enabling the socket.
2. `namcap` reports no errors.
3. After install, nothing runs as root and no system unit is enabled.
4. `pacman -R mirqab` removes every packaged file; the user's
   `~/.config/mirqab` and `~/.local/state/mirqab` stay, as pacman
   packages do.
5. `tools/release.sh --dry-run` prints the steps and changes nothing.

## Checklist

1. `dist/deps.toml`; the capability-to-package lookup in `mirqab status`.
2. `dist/PKGBUILD`, `dist/PKGBUILD-git`, `dist/mirqab.install`.
3. `dist/mirqab.desktop`, `dist/mirqab.svg`.
4. `crates/mirqab/src/cli/completions.rs`.
5. `tests/test-packaging.sh`; CI job `package`.
6. `tools/release.sh`, `tests/test-release.sh`, `CHANGELOG.md`.
7. `docs/release.md` (the owner's steps: tag push, AUR), and the README's
   install and uninstall sections.

## Unverified

- That the `v4_16` and `v1_6` feature floors are the real minimum: build
  once in a container with those exact library versions if one can be
  had; otherwise state the tested versions (4.24, 1.10) in the README.
- `namcap`'s opinion of a package that ships a system unit it does not
  enable (expected: none).
- That `check()` can run the Rust tests in a clean chroot (they need
  `zic` from `tzdata` for plan 016's fixtures, and a private D-Bus
  daemon for the fake services; if the chroot cannot, mark those tests
  `#[ignore]` under a `packaging` cfg and say so here).

### Results (2026-12-08, phase 1)

Checked by a clean-room build: `makepkg` of `dist/PKGBUILD-git` from
this branch, as an unprivileged user in a fresh `archlinux:latest`
container, then `namcap`, `pacman -U`, and `pacman -R`.

- **Floors: not checked.** No container with GTK 4.16 and libadwaita 1.6
  was at hand. Tested with Arch's current packages on 2026-12-08 (the
  development machine has `gtk4 1:4.24.2-1` and `libadwaita
  1:1.10.0-1`). The floors stay as the crates'
  features state them (`crates/mirqab-ui/Cargo.toml:18-19`).
- **namcap: no errors.** It warned about the package, and each warning
  was handled. The `hicolor-icon-theme` and `libgcc` dependencies it
  found are now in `depends`, in place of `gcc-libs`. It called
  `ttf-nerd-fonts-symbols` perhaps unneeded. The font is drawn by name,
  so no library links it. It saw QtQuick and
  Quickshell imports in the haseen example under `/usr/share/doc`, which
  is documentation and never run. There is no system unit yet (above),
  so the question about one waits for plan 015.
- **`check()` passed in the clean container** with no test ignored. No
  test needs `zic` or a D-Bus daemon yet; plan 016 and the fake services
  will answer that part.
- **The empty debug package.** The release profile strips the binaries
  (`Cargo.toml`, `[profile.release]`), so makepkg's `debug` option made an
  empty `mirqab-git-debug` and `gdb-add-index` reported "No debugging
  symbols". `options=(!debug)` turns it off.
- **Install and remove.** The installed files were exactly the list in
  `tests/test-packaging.sh`. `mirqab --version` printed `mirqab 0.1.0`.
  No `mirqab` unit was enabled under `/etc/systemd`, and `pacman -R` left
  no `mirqab` path under `/usr`. `post_install` and `post_remove` printed
  their messages.

### Review (2026-12-08)

Cross-family review (GPT-6.1 Sol) is outstanding: `delegate_task` refused
`codex/gpt-6.1-sol` with `model_unavailable` (the provider advertised
only Claude models and DeepSeek Flash). As in plan 023, a fresh-context
Opus 5.5 reviewer read `c0364cd` as a stopgap. Its findings and what was
done:

| # | Finding | Done |
|---|---------|------|
| 1 | The README's update step rebuilt new source with the clone's old PKGBUILD | The step pulls the clone first |
| 2 | Stock `makepkg.conf` builds and installs an empty `mirqab-git-debug`, which `pacman -R mirqab-git` leaves behind | `options=(!debug)` |
| 3 | `libgcc_s` belongs to `libgcc`; `gcc-libs` pulls every GCC runtime | `libgcc` in `depends` and in the test's table |
| 4 | The test ran neither `prepare()` nor `check()` and ignored cargo's arguments | Both run; the cargo lines are checked |
| 5 | `check()` runs the tests in the user's session, not the sandbox, and can be slow | `--nocheck` is in the README and the PKGBUILD. The clean-container run passed. Not changed otherwise |
| 6 | `python3` is needed by a test | `checkdepends=(python)` |
| 7 | `hicolor-icon-theme` | In `depends` |
| 8 | An open window keeps the old binary after an upgrade | `post_upgrade` says to reopen it |
| 9 | No layer-shell floor; aarch64 untested; which build the test reads | `>=1.0`; `arch=(x86_64)`; stated above |
