#!/bin/bash
# =============================================================================
#  stash/build.sh  —  Anarchy's file manager
#
#  Built from the stash folder of the Anarchy repo at the pinned commit. stash
#  is Anarchy's copy of Omarchy's Folio, with its file-chooser portal backend
#  and FileManager1 service.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"
source "$SCRIPT_DIR/../.github/scripts/anarchy-src.sh"

ANARCHY_COMMIT=0dddc47f28bd630aeb2f9a86063f1a5019087c5f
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
info "Fetching stash at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" stash
SRC="$WORKDIR/anarchy/stash"
VERSION=$(< "$SRC/VERSION")
FULL_RELEASE="${RELEASE}.$(anarchy_snapshot "$WORKDIR/anarchy").mink"
ok "stash ${VERSION}-${FULL_RELEASE}"

emit_nvr stash "$VERSION" "$FULL_RELEASE" "$NVR_ARCH"
nvr_done

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build cmake ninja-build gcc-c++ pkgconf-pkg-config \
    qt6-qtbase-devel qt6-qtbase-private-devel qt6-qtdeclarative-devel \
    glib2-devel fontconfig-devel wayland-devel zlib-ng-compat-devel

info "Building stash..."
cmake -S "$SRC" -B "$WORKDIR/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr -DBUILD_TESTING=OFF
cmake --build "$WORKDIR/build"
STAGE="$WORKDIR/stage"
DESTDIR="$STAGE" cmake --install "$WORKDIR/build"
[[ -x "$STAGE/usr/bin/stash" ]] || die "stash was not installed"

# Every staged file, and the directories no installed package already owns.
FILES=$(cd "$STAGE" && find . \( -type f -o -type l \) | sed 's|^\.||' | sort)
DIRS=$(cd "$STAGE" && find . -mindepth 1 -type d | sed 's|^\.||' | sort \
    | while read -r d; do rpm -qf "$d" >/dev/null 2>&1 || echo "%dir $d"; done)

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/stash.spec" <<SPEC
%global debug_package %{nil}

Name:           stash
Version:        ${VERSION}
Release:        ${FULL_RELEASE}%{?dist}
Summary:        Anarchy's file manager
License:        MIT
URL:            https://github.com/itzNOELdev/anarchy/tree/main/stash
# QML modules and image plugins load at runtime, unseen by the ELF scan.
Requires:       qt6-qtdeclarative
Requires:       qt6-qtimageformats
Requires:       qt6-qtmultimedia
Requires:       qt6-qtsvg
Requires:       qt6-qtwayland
Requires:       libarchive
Requires:       xdg-utils
Requires:       hicolor-icon-theme
Recommends:     ffmpegthumbnailer
Recommends:     poppler-utils
Recommends:     gvfs
Recommends:     jq

%description
stash is a keyboard-first file manager that follows the Anarchy theme
and language, with a file-chooser portal backend. It is Anarchy's copy of
Omarchy's Folio.

%install
cp -a "$STAGE/." %{buildroot}/

%files
${DIRS}
${FILES}

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${FULL_RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/stash.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "stash-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
