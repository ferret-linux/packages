#!/bin/bash
# =============================================================================
#  yt-dlp/build.sh  —  downloads video and audio from websites
#
#  Repackages upstream's release unchanged, checked against its published
#  checksums: sites change often, and Fedora's copy falls months behind the
#  fixes.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

URL=https://github.com/yt-dlp/yt-dlp
VERSION=$(gh_latest_release yt-dlp/yt-dlp)

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Download and verify
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build python3

info "Downloading yt-dlp ${VERSION}..."
fetch_tarball "$URL/releases/download/${VERSION}/yt-dlp.tar.gz" "$WORKDIR/yt-dlp.tar.gz"
describe_rpm yt-dlp "$VERSION" noarch
describe_done
RELEASE=$(mink_release)
curl -fsSL --retry 3 "$URL/releases/download/${VERSION}/SHA2-256SUMS" -o "$WORKDIR/SHA2-256SUMS"
(cd "$WORKDIR" && sha256sum -c --ignore-missing --strict SHA2-256SUMS) || die "Checksum mismatch for yt-dlp.tar.gz"
tar -xf "$WORKDIR/yt-dlp.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/yt-dlp"
reported=$(python3 "$SRC/yt-dlp" --version) || die "yt-dlp doesn't run"
[[ $reported == "$VERSION" ]] || die "yt-dlp is ${reported}, not ${VERSION}"

# 2 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
spec_from "$(dirname "${BASH_SOURCE[0]}")/yt-dlp.spec" "$RPMBUILD/SPECS/yt-dlp.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    upstream_url="${URL}" \
    src_dir="${SRC}" \
    changelog_date="${CHANGELOG_DATE}"

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/yt-dlp.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "yt-dlp-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
