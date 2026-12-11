#!/bin/bash
# =============================================================================
#  rouse/build.sh  —  Anarchy's native boot splash and disk unlock
#
#  Built from the rouse folder of the Anarchy repo at the pinned commit. rouse
#  is Anarchy's copy of omarchy-splashd: it draws the boot splash and the disk
#  unlock prompt on DRM/KMS. The initramfs module that runs it comes with the
#  image; the helpers it calls (/usr/lib/anarchy-splash/answer, power-button)
#  come with the desktop's splash scripts.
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
info "Fetching rouse at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" rouse
SRC="$WORKDIR/anarchy/rouse"
VERSION=$(< "$SRC/VERSION")
FULL_RELEASE="${RELEASE}.$(anarchy_snapshot "$WORKDIR/anarchy").mink"
ok "rouse ${VERSION}-${FULL_RELEASE}"

emit_nvr rouse "$VERSION" "$FULL_RELEASE" "$NVR_ARCH"
nvr_done

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build make gcc pkgconf-pkg-config \
    libdrm-devel freetype-devel libinput-devel libxkbcommon-devel systemd-devel

info "Building rouse..."
make -C "$SRC" CFLAGS="${CFLAGS:-$(rpm --eval '%{optflags}')}" LDFLAGS="$(rpm --eval '%{build_ldflags}')"
STAGE="$WORKDIR/stage"
make -C "$SRC" DESTDIR="$STAGE" PREFIX=/usr install
install -Dm644 "$SRC/LICENSE" "$STAGE/usr/share/licenses/rouse/LICENSE"
install -Dm644 "$SRC/README.md" "$STAGE/usr/share/doc/rouse/README.md"
[[ -x "$STAGE/usr/lib/anarchy-splash/rouse" ]] || die "rouse was not installed"

# Every staged file, and the directories no installed package already owns.
FILES=$(cd "$STAGE" && find . \( -type f -o -type l \) | sed 's|^\.||' | sort)
DIRS=$(cd "$STAGE" && find . -mindepth 1 -type d | sed 's|^\.||' | sort \
    | while read -r d; do rpm -qf "$d" >/dev/null 2>&1 || echo "%dir $d"; done)

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/rouse.spec" <<SPEC
%global debug_package %{nil}

Name:           rouse
Version:        ${VERSION}
Release:        ${FULL_RELEASE}%{?dist}
Summary:        Anarchy's native boot splash and disk unlock
License:        MIT
URL:            https://github.com/itzNOELdev/anarchy/tree/main/rouse
Requires:       google-noto-sans-mono-fonts

%description
rouse draws Anarchy's boot splash and disk unlock prompt straight on
DRM/KMS, without Plymouth, and hands off to the greeter. It is Anarchy's
copy of omarchy-splashd.

%install
cp -a "$STAGE/." %{buildroot}/

%files
${DIRS}
${FILES}

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${FULL_RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/rouse.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "rouse-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
