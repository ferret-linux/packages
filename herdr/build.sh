#!/bin/bash
# =============================================================================
#  herdr/build.sh  —  terminal workspace manager for coding agents
#
#  Built from upstream's release tag unchanged, with Fedora's Cargo and Zig.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

URL=https://github.com/herdrdev/herdr
VERSION=$(gh_latest_release herdrdev/herdr)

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
build_deps rpm-build cargo rust gcc zig

info "Downloading herdr ${VERSION}..."
fetch_tarball "$URL/archive/refs/tags/v${VERSION}.tar.gz" "$WORKDIR/src.tar.gz"
describe_rpm herdr "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/herdr-${VERSION}"
[[ -f "$SRC/Cargo.toml" ]] || die "Unexpected archive layout"

# 2 — Build
# =============================================================================
info "Building herdr..."
export CARGO_HOME="$WORKDIR/cargo-home" CARGO_TARGET_DIR="$WORKDIR/target"
ZIG=$(command -v zig)
export ZIG ZIG_GLOBAL_CACHE_DIR="$WORKDIR/zig-cache"
cargo build --release --locked --manifest-path "$SRC/Cargo.toml"
BINARY="$CARGO_TARGET_DIR/release/herdr"
[[ -x "$BINARY" ]] || die "herdr was not built"

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
spec_from "$(dirname "${BASH_SOURCE[0]}")/herdr.spec" "$RPMBUILD/SPECS/herdr.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    upstream_url="${URL}" \
    binary="${BINARY}" \
    src_dir="${SRC}" \
    changelog_date="${CHANGELOG_DATE}"

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/herdr.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "herdr-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
