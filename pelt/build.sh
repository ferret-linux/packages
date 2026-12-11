#!/bin/bash
# =============================================================================
#  pelt/build.sh  —  Anarchy's video wallpaper engine
#
#  Built from the pelt folder of the Anarchy repo at the pinned commit. pelt is
#  Anarchy's copy of owe. It links mpv and ffmpeg from negativo17 multimedia,
#  the copies Mink ships, so the build enables that repo too.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"
source "$SCRIPT_DIR/../.github/scripts/anarchy-src.sh"

ANARCHY_COMMIT=e9665bb4ce302db4f1cd9a6d5905983f5af75511
RELEASE=1

info() { echo "[•] $*"; }
ok()   { echo "[✓] $*"; }
die()  { echo "[✗] $*" >&2; exit 1; }

if ! (( NVR_MODE )); then
    rm -rf /root
    mkdir -p /root/
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Source and version
# =============================================================================
info "Fetching pelt at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" pelt
SRC="$WORKDIR/anarchy/pelt"
VERSION=$(sed -n "s/^ *version *: *'\([^']*\)'.*/\1/p" "$SRC/meson.build" | head -1)
[[ -n "$VERSION" ]] || die "Could not read pelt's version from meson.build"
FULL_RELEASE="${RELEASE}.$(anarchy_snapshot "$WORKDIR/anarchy").mink"
ok "pelt ${VERSION}-${FULL_RELEASE}"

emit_nvr pelt "$VERSION" "$FULL_RELEASE" "$NVR_ARCH"
nvr_done

# 2 — Build
# =============================================================================
info "Enabling negativo17 multimedia..."
dnf install -y -q dnf5-plugins --setopt=install_weak_deps=False
dnf config-manager addrepo --from-repofile=https://negativo17.org/repos/fedora-multimedia.repo

info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build meson ninja-build gcc pkgconf-pkg-config \
    wayland-devel wayland-protocols-devel libepoxy-devel systemd-devel \
    mesa-libEGL-devel mesa-libGL-devel mesa-libGLES-devel \
    mpv-devel ffmpeg-devel

info "Building pelt..."
meson setup "$WORKDIR/build" "$SRC" --prefix=/usr --buildtype=release
meson compile -C "$WORKDIR/build"
STAGE="$WORKDIR/stage"
DESTDIR="$STAGE" meson install -C "$WORKDIR/build"

# The unit, the idle hook and the theme-set hook, where the desktop looks for
# them; the unit runs the packaged daemon, not a per-user install.
install -d "$STAGE/usr/lib/systemd/user"
sed 's|%h/.local/bin/peltd|/usr/bin/peltd|' "$SRC/systemd/peltd.service" \
    > "$STAGE/usr/lib/systemd/user/peltd.service"
grep -q '/usr/bin/peltd' "$STAGE/usr/lib/systemd/user/peltd.service" || die "peltd.service still runs a per-user peltd"
install -Dm755 "$SRC/hooks/pelt-idle" "$STAGE/usr/bin/pelt-idle"
install -Dm644 "$SRC/hooks/theme-set.d/10-pelt-sync" "$STAGE/usr/share/pelt/10-pelt-sync"
install -Dm644 "$SRC/config/config.toml" "$STAGE/usr/share/doc/pelt/config.toml.example"
install -Dm644 "$SRC/README.md" "$STAGE/usr/share/doc/pelt/README.md"
install -Dm644 "$SRC/NOTICE" "$STAGE/usr/share/licenses/pelt/NOTICE"
for bin in pelt peltd pelt-render; do
    [[ -x "$STAGE/usr/bin/$bin" ]] || die "$bin was not installed"
done

# Every staged file, and the directories no installed package already owns.
FILES=$(cd "$STAGE" && find . \( -type f -o -type l \) | sed 's|^\.||' | sort)
DIRS=$(cd "$STAGE" && find . -mindepth 1 -type d | sed 's|^\.||' | sort \
    | while read -r d; do rpm -qf "$d" >/dev/null 2>&1 || echo "%dir $d"; done)

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/pelt.spec" <<SPEC
%global debug_package %{nil}

Name:           pelt
Version:        ${VERSION}
Release:        ${FULL_RELEASE}%{?dist}
Summary:        Video wallpaper engine for Anarchy's Hyprland desktop
License:        MIT
URL:            https://github.com/itzNOELdev/anarchy/tree/main/pelt
Requires:       socat

%description
pelt plays video and GIF backgrounds on Wayland, decoding once for every
monitor, and hands the desktop to Anarchy's shell for theme intros and the
lock screen. It is Anarchy's copy of owe.

%install
cp -a "$STAGE/." %{buildroot}/

%files
${DIRS}
${FILES}

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${FULL_RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/pelt.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "pelt-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
rpm -qp --requires "$RPM_FILE" | grep -E "mpv|av|socat"
