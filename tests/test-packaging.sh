# tests/test-packaging.sh — the Arch package (plan 020): dist/PKGBUILD-git and
# dist/mirqab.install parse and pass shellcheck; the PKGBUILD's own build()
# and package(), run with cargo stubbed out, install exactly the listed files
# with the right modes; depends names the package of every library the
# binaries link; pkgver() orders untagged builds below tagged ones; the
# scriptlet runs no command and prints the README's start command.
# mirqab:covers dist/PKGBUILD-git dist/mirqab.install

sandbox
build_bins

pkgbuild="$REPO/dist/PKGBUILD-git"
scriptlet="$REPO/dist/mirqab.install"

capture bash -n "$pkgbuild"
status_is "the PKGBUILD parses" 0 "$STATUS"
capture bash -n "$scriptlet"
status_is "the scriptlet parses" 0 "$STATUS"
if command -v shellcheck >/dev/null 2>&1; then
    # makepkg sets srcdir and pkgdir, reads the metadata variables, and runs
    # each function under errexit, so a failed cd stops the build.
    capture shellcheck -s bash -e SC2034,SC2154,SC2164 "$pkgbuild" "$scriptlet"
    status_is "the PKGBUILD and the scriptlet pass shellcheck" 0 "$STATUS"
    is "and shellcheck reports nothing" "" "$OUTPUT"
else
    not_ok "shellcheck is installed"
fi

# A source tree as makepkg's prepare() would leave it, with the debug
# binaries standing in for the release build.
# makepkg exports both to the functions it runs.
export srcdir="$SANDBOX/src" pkgdir="$SANDBOX/pkg"
tree="$srcdir/mirqab"
mkdir -p "$tree/target/release" "$pkgdir"
for f in dist share docs contrib LICENSE NOTICE.md README.md; do
    ln -s "$REPO/$f" "$tree/$f"
done
cp "$BIN/mirqab" "$BIN/mirqab-ui" "$tree/target/release/"

# run_pkgbuild FUNCTION — as makepkg runs it: in a fresh shell that starts
# in srcdir, under errexit. cargo only writes its arguments to $CARGO_LOG,
# and rustc names the host.
export CARGO_LOG="$SANDBOX/cargo.log"
run_pkgbuild() {
    bash -Eeuo pipefail -c '
        cd "$1" && source "$2"
        cargo() { printf "cargo %s\n" "$*" >>"$CARGO_LOG"; }
        rustc() { echo x86_64-unknown-linux-gnu; }
        "$3"' _ "$srcdir" "$pkgbuild" "$1"
}
for fn in prepare build check package; do
    capture run_pkgbuild "$fn"
    status_is "$fn() runs" 0 "$STATUS"
    is "$fn() prints nothing" "" "$OUTPUT"
done
# The cargo calls the Rust packaging rules ask for: fetch with the lock in
# prepare(), build and test offline, and build both installed binaries.
is "the cargo calls" "cargo fetch --locked --target x86_64-unknown-linux-gnu
cargo build --frozen --release -p mirqab -p mirqab-ui
cargo test --frozen --workspace --exclude mirqab-ui" "$(<"$CARGO_LOG")"
for c in mirqab mirqab-ui; do
    is "$c is a workspace crate" "name = \"$c\"" "$(grep -m1 -x "name = \"$c\"" "$REPO/crates/$c/Cargo.toml" || true)"
done

expected="/usr/bin/mirqab
/usr/bin/mirqab-ui
/usr/lib/systemd/user/mirqab-ui.service
/usr/lib/systemd/user/mirqab.service
/usr/lib/systemd/user/mirqab.socket
/usr/share/applications/mirqab.desktop
/usr/share/bash-completion/completions/mirqab
/usr/share/doc/mirqab/README.md
/usr/share/doc/mirqab/cli.md
/usr/share/doc/mirqab/contrib/haseen/mirqab.bar/README.md
/usr/share/doc/mirqab/contrib/haseen/mirqab.bar/Widget.qml
/usr/share/doc/mirqab/contrib/haseen/mirqab.bar/manifest.json
/usr/share/doc/mirqab/contrib/waybar/README.md
/usr/share/fish/vendor_completions.d/mirqab.fish
/usr/share/icons/hicolor/scalable/apps/mirqab.svg
/usr/share/icons/hicolor/symbolic/apps/mirqab-symbolic.svg
/usr/share/licenses/mirqab-git/LICENSE
/usr/share/licenses/mirqab-git/NOTICE.md
/usr/share/mirqab/config.schema.json
/usr/share/zsh/site-functions/_mirqab"
files="$(cd "$pkgdir" && find . ! -type d | sed 's#^\.##' | LC_ALL=C sort)"
is "the package holds exactly the listed files" "$expected" "$files"
is "nothing in it is a link" "" "$(cd "$pkgdir" && find . -type l)"
modes="$(cd "$pkgdir" && find . -type f -printf '%m %p\n' | grep -v '^644 ' | LC_ALL=C sort)"
is "only the two binaries are executable" "755 ./usr/bin/mirqab
755 ./usr/bin/mirqab-ui" "$modes"

# A unit or an example added under dist/ or contrib/ is packaged too.
for u in "$REPO"/dist/*.service "$REPO"/dist/*.socket; do
    [[ -f $pkgdir/usr/lib/systemd/user/${u##*/} ]] || not_ok "dist/${u##*/} is packaged"
done
while IFS= read -r f; do
    [[ -f $pkgdir/usr/share/doc/mirqab/$f ]] || not_ok "$f is packaged"
done < <(cd "$REPO" && git ls-files contrib)
ok

is "the zsh completion is an autoload function" "#compdef mirqab" \
    "$(head -n1 "$pkgdir/usr/share/zsh/site-functions/_mirqab")"
like "the bash completion registers itself" "$(<"$pkgdir/usr/share/bash-completion/completions/mirqab")" "complete "
like "the fish completion names the command" "$(<"$pkgdir/usr/share/fish/vendor_completions.d/mirqab.fish")" "complete -c mirqab"

# depends: the package of every library the binaries link. A library not in
# this table fails here, so a new link (libpulse for the Volume tab) adds
# its package to depends and a row here.
declare -A owner=(
    [libc.so.6]=glibc [libm.so.6]=glibc [libgcc_s.so.1]=libgcc
    [ld-linux-x86-64.so.2]=glibc
    [libglib-2.0.so.0]=glib2 [libgobject-2.0.so.0]=glib2 [libgio-2.0.so.0]=glib2
    [libgraphene-1.0.so.0]=graphene [libpango-1.0.so.0]=pango
    [libgtk-4.so.1]=gtk4 [libadwaita-1.so.0]=libadwaita
    [libgtk4-layer-shell.so.0]=gtk4-layer-shell [libsqlite3.so.0]=sqlite
)
# shellcheck source=/dev/null
depends="$(source "$pkgbuild" && printf '%s\n' "${depends[@]%%[<>=]*}")"
needed="$(readelf -d "$BIN/mirqab" "$BIN/mirqab-ui" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort -u)"
[[ -n $needed ]] || not_ok "readelf lists the binaries' libraries"
while IFS= read -r lib; do
    if [[ -z ${owner[$lib]:-} ]]; then
        not_ok "the package of $lib is known (add it to depends and to this table)"
    elif ! grep -qx "${owner[$lib]}" <<<"$depends"; then
        not_ok "depends names ${owner[$lib]} for $lib"
    else
        ok
    fi
done <<<"$needed"
like "depends names the glyph font" "$depends" "ttf-nerd-fonts-symbols"
like "and the icon theme the icons go into" "$depends" "hicolor-icon-theme"
# shellcheck source=/dev/null
is "the toolkit floors match the crates' features (architecture §2.2)" \
    "gtk4>=1:4.16 gtk4-layer-shell>=1.0 libadwaita>=1:1.6" \
    "$(source "$pkgbuild" && printf '%s\n' "${depends[@]}" | grep -E '^(gtk4|gtk4-layer-shell|libadwaita)[<>=]' | xargs)"
like "mirqab-ui builds against GTK 4.16" "$(<"$REPO/crates/mirqab-ui/Cargo.toml")" '"v4_16"'
like "and libadwaita 1.6" "$(<"$REPO/crates/mirqab-ui/Cargo.toml")" '"v1_6"'

# pkgver(): r<count>.g<hash> before the first tag, <tag>.r<n>.g<hash> after,
# and the first tagged build sorts above every untagged one.
repo="$srcdir/vcs/mirqab"
mkdir -p "$repo"
commit() { git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m "$1"; }
git -C "$repo" init -q
commit one
commit two
capture bash -c 'cd "$1" && source "$2" && pkgver' _ "$srcdir/vcs" "$pkgbuild"
untagged="$OUTPUT"
is "an untagged build counts commits" "r2.g$(git -C "$repo" rev-parse --short=7 HEAD)" "$untagged"
git -C "$repo" tag v0.1.0
commit three
capture bash -c 'cd "$1" && source "$2" && pkgver' _ "$srcdir/vcs" "$pkgbuild"
is "a tagged build counts from its tag" "0.1.0.r1.g$(git -C "$repo" rev-parse --short=7 HEAD)" "$OUTPUT"
if command -v vercmp >/dev/null 2>&1; then
    is "the first tagged build is an upgrade" 1 "$(vercmp "$OUTPUT" "r9999.gfffffff")"
else
    not_ok "vercmp is installed (pacman)"
fi

# The scriptlet enables, starts and stops nothing: systemctl is a stub that
# prints STUB-CALLED. It prints the start command the README gives.
capture bash -c 'source "$1"; post_install; post_upgrade; post_remove' _ "$scriptlet"
status_is "the scriptlet's functions run" 0 "$STATUS"
unlike "the scriptlet runs no command" "$OUTPUT" "STUB-CALLED"
start="systemctl --user enable --now mirqab.socket mirqab.service"
like "it prints the start command" "$OUTPUT" "$start"
like "the README gives the same command" "$(<"$REPO/README.md")" "$start"
is "no file under dist/ runs systemctl enable" "" \
    "$(grep -rnE 'systemctl.*enable' "$REPO/dist" | grep -vE "echo '" || true)"
