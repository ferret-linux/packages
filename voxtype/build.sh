#!/bin/bash
# =============================================================================
#  voxtype/build.sh — Voxtype push-to-talk dictation, from source
#
#  Built with upstream's own Fedora spec (packaging/rpm/voxtype.spec in the
#  release), so its flags, features and file layout are upstream's: an AVX2
#  CPU daemon and a Vulkan daemon (whisper.cpp built in), the Parakeet/Cohere
#  GGUF workers for both, the OSD and meetings windows, man pages,
#  completions and the user service. Release profile: fat LTO, one codegen
#  unit, opt-level 3; x86-64-v3 (Haswell) floor with an ISA check.
#
#  One change: /usr/bin/voxtype is a packaged link to the Vulkan daemon.
#  Upstream creates it at install time pointing at the CPU daemon, for
#  `voxtype setup gpu --enable` to repoint, which cannot write /usr on a bootc
#  system. The Vulkan daemon runs on the CPU when there is no GPU, and works on
#  AMD, Intel and NVIDIA GPUs; /usr/lib/voxtype/voxtype-avx2 stays for the rare
#  old GPU it cannot use (see `voxtype setup gpu --status`).
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

URL=https://github.com/peteonrails/voxtype
WORKDIR=$(mktemp -d /tmp/voxtype.XXXXXX)

# which: upstream's tests symlink it into a fake PATH, and fedora-bootc has
# none (without it two %check tests fail). dbus-daemon: the tray tests run
# themselves under dbus-run-session, and fedora-bootc has dbus-broker
# only (without it four tray_protocol tests fail).
dnf install -y -q --setopt=install_weak_deps=False rpm-build which dbus-daemon binutils

# 1 — Source and upstream's spec
# =============================================================================
# Held at 1.4.5: 2.0's own speech engine cannot load Parakeet 110M, the model
# dictation in Anarchy starts on, and 2.0 drops the daemons Anarchy runs by path
# (default/voxtype/tiers.json there). Both have to change together.
VERSION=1.4.5
TAG="v$VERSION"
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
TARBALL="$RPMBUILD/SOURCES/voxtype-$VERSION.tar.gz"
fetch_tarball "$URL/archive/refs/tags/$TAG.tar.gz" "$TARBALL"
SPEC="$RPMBUILD/SPECS/voxtype.spec"
tar -xzOf "$TARBALL" "voxtype-$VERSION/packaging/rpm/voxtype.spec" >"$SPEC" ||
    die "the release has no packaging/rpm/voxtype.spec"
SPEC_VERSION=$(rpmspec -q --srpm --qf '%{version}\n' "$SPEC")
[[ $SPEC_VERSION == "$VERSION" ]] || die "upstream's spec is for $SPEC_VERSION, not $VERSION"
ok "voxtype $TAG"

# 2 — Build dependencies: the spec's own (-devel versions are recorded)
# =============================================================================
DEPS=$(rpmspec -q --buildrequires "$SPEC")
mapfile -t DEPS <<<"$DEPS"
((${#DEPS[@]} > 5)) || die "cannot read the spec's BuildRequires"
build_deps "${DEPS[@]}"

PKGS=$(rpmspec -q --qf '%{name}\n' "$SPEC")
mapfile -t PKGS <<<"$PKGS"
for pkg in "${PKGS[@]}"; do
    describe_rpm "$pkg" "$VERSION" "$NVR_ARCH"
done
describe_done
RELEASE=$(mink_release)

# 3 — Adapt the spec (each change is checked: a reworked upstream spec stops
#     the build instead of building something else)
# =============================================================================
edit() {
    local what=$1 expr=$2
    local before after
    before=$(sha256sum "$SPEC")
    sed -i -E "$expr" "$SPEC"
    after=$(sha256sum "$SPEC")
    [[ $after != "$before" ]] || die "spec edit did not apply: $what"
}
edit release "s/^Release:.*/Release:        ${RELEASE}%{?dist}/"
edit "voxtype link" 's|^(ln -s \.\./lib/voxtype/voxtype-osd %\{buildroot\}%\{_bindir\}/voxtype-osd)$|\1\nln -s ../lib/voxtype/voxtype-vulkan %{buildroot}%{_bindir}/voxtype|'
edit "voxtype file" 's|^%ghost %\{_bindir\}/voxtype$|%{_bindir}/voxtype|'
# The Codex jail test runs bwrap, which needs unprivileged user namespaces:
# build containers have none. Every other test runs.
edit "skip jail test" 's|^(%\{vt_haswell_env\} cargo test --release --locked)$|\1 -- --skip meeting::assistant::tests::codex_runs_in_a_jail_that_hides_home|'
# The preview tests put a stand-in OSD on PATH, but voxtype looks beside its own
# binary first and finds the one %build left there (voxtype issue 1272). It is
# already installed into the buildroot by the time the tests run.
edit "preview tests" 's|^(%\{vt_haswell_env\} cargo test --release .*)$|rm -f target/release/voxtype-osd-gtk4\n\1|'
# One test at a time: several write a script and run it at once, which fails
# with "Text file busy" when another test starts a process in between.
edit "serial tests" 's|^(%\{vt_haswell_env\} cargo test --release .* --) |\1 --test-threads=1 |'
# The overlay and the history window take their colors and style from Omarchy's
# theme folder; Anarchy keeps the same files in its own.
cat >"$WORKDIR/theme-folder" <<'THEME'
#!/bin/bash
set -euo pipefail
for file in src/osd/theme.rs src/osd/shell_style.rs src/osd/style.rs quickshell/history.qml; do
    grep -qE '\.(local/state|config)/omarchy' "$file" || {
        printf '%s no longer names the theme folder\n' "$file" >&2
        exit 1
    }
    sed -i -E 's#\.(local/state|config)/omarchy#.\1/anarchy#g' "$file"
done
THEME
edit "theme folder" "s|^(%autosetup .*)$|\1\nbash $WORKDIR/theme-folder|"
# The binaries must run on every AVX2 CPU, so AVX-512 (zmm registers) may only
# be in the speech engine's avx512 module, which is used after asking the CPU,
# and in the standard library's helpers when only that module calls them.
# Function names tell; rpmbuild strips them from what is packaged.
cat >"$WORKDIR/check-isa" <<'CHECK'
#!/bin/bash
set -euo pipefail
for bin in "$@"; do
    stray=$(objdump -d --no-show-raw-insn "$bin" |
        awk '/^[0-9a-f]+ <.*>:$/ { fn = $2; next }
            fn !~ /10voxasr_x866avx512|9core_arch3x86[0-9]*avx512/ &&
                /%zmm|<.*9core_arch3x86[0-9]*avx512/ { print fn }' | sort | uniq -c)
    [[ -z $stray ]] || {
        printf '%s uses AVX-512 outside its checked module:\n%s\n' "$bin" "$stray" >&2
        exit 1
    }
done
CHECK
edit "keep function names" 's|^(export CARGO_HOME=.*)$|\1 CARGO_PROFILE_RELEASE_STRIP=none|'
edit "ISA check" "s|^%install$|bash $WORKDIR/check-isa variants/*\n\n%install|"
ok "Spec adapted"

# 4 — Build
# =============================================================================
info "Building (upstream's spec: CPU and Vulkan daemons, workers, OSD, tests)..."
TIMEFORMAT='[•] rpmbuild: %R s wall, %U s user, %S s system'
time rpmbuild --define "_topdir $RPMBUILD" -bb "$SPEC" 2>&1 | grep -v '^Wrote:'
for pkg in "${PKGS[@]}"; do
    f=$(find "$RPMBUILD/RPMS" -name "$pkg-$VERSION-*.rpm" -print -quit)
    [[ -f $f ]] || die "$pkg RPM not built"
    cp "$f" /output/
done

# 5 — Check and smoke test
# =============================================================================
info "Installing them..."
dnf install -y -q --setopt=install_weak_deps=False /output/voxtype-*.rpm
TARGET=$(readlink -f /usr/bin/voxtype)
[[ $TARGET == /usr/lib/voxtype/voxtype-vulkan ]] ||
    die "/usr/bin/voxtype does not point at the Vulkan daemon"
voxtype --version
for f in /output/*.rpm; do
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}  %{SIZE}\n' "$f"
done
ok "voxtype RPMs ready"
