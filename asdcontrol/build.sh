#!/bin/bash
# =============================================================================
#  asdcontrol/build.sh  —  brightness of Apple's USB displays
#
#  Built from upstream's latest commit: it has never tagged a release, so the
#  version is the one the source names. A udev rule gives the user at the machine the two displays it knows,
#  so it needs no root.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

URL=https://github.com/nikosdion-archive/asdcontrol

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Download
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build gcc-c++ systemd-rpm-macros

command -v git >/dev/null || dnf install -y -q --setopt=install_weak_deps=False git-core
HEAD=$(git ls-remote "$URL.git" HEAD)
COMMIT=${HEAD%%[[:space:]]*}
[[ $COMMIT =~ ^[0-9a-f]{40}$ ]] || die "Failed to detect the latest commit"

info "Downloading asdcontrol ${COMMIT:0:7}..."
fetch_tarball "$URL/archive/${COMMIT}.tar.gz" "$WORKDIR/src.tar.gz"
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/asdcontrol-${COMMIT}"
VERSION=$(sed -n 's/^#define VERSION "\([0-9.]*\)"$/\1/p' "$SRC/asdcontrol.cpp")
[[ -n $VERSION ]] || die "Failed to read the version from the source"
ok "asdcontrol ${VERSION}"

describe_rpm asdcontrol "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)

# 2 — RPM
# =============================================================================
RECIPE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
spec_from "$RECIPE/asdcontrol.spec" "$RPMBUILD/SPECS/asdcontrol.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    upstream_url="${URL}" \
    src_dir="${SRC}" \
    recipe_dir="${RECIPE}" \
    changelog_date="${CHANGELOG_DATE}"

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/asdcontrol.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "asdcontrol-${VERSION}-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/

# 3 — Smoke test
# =============================================================================
dnf install -y -q --setopt=install_weak_deps=False "$RPM_FILE" systemd-udev
asdcontrol --list-all
udevadm verify --no-summary /usr/lib/udev/rules.d/70-asdcontrol.rules
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
