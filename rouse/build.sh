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
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"
source "$SCRIPT_DIR/../.github/scripts/anarchy-src.sh"

ANARCHY_COMMIT=20308fe597e3f319e5bd7de662f817def3629d58

if [[ $MODE == "build" ]]; then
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
SNAPSHOT=$(anarchy_snapshot "$WORKDIR/anarchy")
ok "rouse ${VERSION} (${SNAPSHOT})"

describe_rpm rouse "$VERSION" "$NVR_ARCH" "$SNAPSHOT"

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
build_deps \
    rpm-build make gcc pkgconf-pkg-config \
    libdrm-devel freetype-devel libinput-devel libxkbcommon-devel systemd-devel
TREES=$(anarchy_trees "$WORKDIR/anarchy" rouse)
describe_source "anarchy:$TREES"
describe_done
FULL_RELEASE=$(mink_release "$SNAPSHOT")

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
