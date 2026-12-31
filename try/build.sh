#!/bin/bash
# =============================================================================
#  try/build.sh  —  quick experiment directories, from tobi/try
#
#  Packages upstream's Ruby script and its two libraries from the release tag,
#  unchanged.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

URL=https://github.com/tobi/try
# try tags its releases without publishing them as GitHub releases.
VERSION=$(git_latest_tag "$URL.git")

# /root is a dangling symlink to var/roothome in fedora-bootc: replace it

# with a real directory, for the tools that write to $HOME.

# shellcheck disable=SC2114

rm -rf /root
mkdir -p /root/

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Source
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build

info "Downloading try ${VERSION}..."
fetch_tarball "$URL/archive/refs/tags/v${VERSION}.tar.gz" "$WORKDIR/src.tar.gz"
describe_rpm try "$VERSION" noarch
describe_done
RELEASE=$(mink_release)
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/try-${VERSION}"
for f in try.rb lib/tui.rb lib/fuzzy.rb LICENSE; do
    [[ -f "$SRC/$f" ]] || die "Missing $f in the release"
done

# 2 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
spec_from "$(dirname "${BASH_SOURCE[0]}")/try.spec" "$RPMBUILD/SPECS/try.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    upstream_url="${URL}" \
    src_dir="${SRC}" \
    changelog_date="${CHANGELOG_DATE}"

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/try.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "try-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
