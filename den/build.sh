#!/bin/bash
# =============================================================================
#  den/build.sh  —  Anarchy's Settings app
#
#  Built from the den folder of the Anarchy repo at the pinned commit. den is
#  Anarchy's copy of ipkalid's Settings app for Omarchy.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"
source "$SCRIPT_DIR/../.github/scripts/anarchy-src.sh"

ANARCHY_COMMIT=abc88d7cadf33cbd51e31dd1b2daba80078edfef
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
info "Fetching den at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" den
SRC="$WORKDIR/anarchy/den"
VERSION=$(sed -n 's/^#define DEN_VERSION "\(.*\)"$/\1/p' "$SRC/src/version.h")
[[ -n $VERSION ]] || die "no DEN_VERSION in src/version.h"
FULL_RELEASE="${RELEASE}.$(anarchy_snapshot "$WORKDIR/anarchy").mink"
ok "den ${VERSION}-${FULL_RELEASE}"

emit_nvr den "$VERSION" "$FULL_RELEASE" "$NVR_ARCH"
nvr_done

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build make gcc-c++ qt6-qtbase-devel qt6-qtdeclarative-devel

info "Building den..."
mkdir -p "$WORKDIR/build"
(cd "$WORKDIR/build" && qmake6 "$SRC/den.pro" && make -j"$(nproc)")
STAGE="$WORKDIR/stage"
install -Dm755 "$WORKDIR/build/den" "$STAGE/usr/bin/den"
install -Dm644 "$SRC/pkgbuild/den.desktop" "$STAGE/usr/share/applications/den.desktop"
install -Dm644 "$SRC/pkgbuild/den.svg" "$STAGE/usr/share/icons/hicolor/scalable/apps/den.svg"
install -Dm644 "$SRC/LICENSE" "$STAGE/usr/share/licenses/den/LICENSE"
install -Dm644 "$SRC/README.md" "$STAGE/usr/share/doc/den/README.md"
[[ -x "$STAGE/usr/bin/den" ]] || die "den was not installed"

# Every staged file, and the directories no installed package already owns.
FILES=$(cd "$STAGE" && find . \( -type f -o -type l \) | sed 's|^\.||' | sort)
DIRS=$(cd "$STAGE" && find . -mindepth 1 -type d | sed 's|^\.||' | sort \
    | while read -r d; do rpm -qf "$d" >/dev/null 2>&1 || echo "%dir $d"; done)

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/den.spec" <<SPEC
%global debug_package %{nil}

Name:           den
Version:        ${VERSION}
Release:        ${FULL_RELEASE}%{?dist}
Summary:        Anarchy's Settings app
License:        MIT
URL:            https://github.com/itzNOELdev/anarchy/tree/main/den
# QML modules and image plugins load at runtime, unseen by the ELF scan.
Requires:       qt6-qtdeclarative
Requires:       qt6-qtimageformats
Requires:       qt6-qtwayland
Requires:       hyprland
Requires:       squashfs-tools
Requires:       hicolor-icon-theme
Recommends:     NetworkManager
Recommends:     bluez
Recommends:     pulseaudio-utils
Recommends:     power-profiles-daemon
Recommends:     brightnessctl
Recommends:     jetbrainsmono-nerd-fonts

%description
den changes Wi-Fi, sound, displays, keyboard, appearance and the rest of
Anarchy's settings without editing config files. It is Anarchy's copy of
ipkalid's Settings app for Omarchy.

%install
cp -a "$STAGE/." %{buildroot}/

%files
${DIRS}
${FILES}

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${FULL_RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/den.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "den-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
