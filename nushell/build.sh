#!/bin/bash
# =============================================================================
#  nushell/build.sh  —  the shell that works on data instead of text
#
#  Built from upstream's latest release tag unchanged: Fedora's is years
#  behind, and setup files written for a current Nushell don't load in it.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

URL=https://github.com/nushell/nushell

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

# 1 — Version: the latest release tag
# =============================================================================
if ! command -v git >/dev/null; then
    dnf install -y -q git-core --setopt=install_weak_deps=False
fi
TAG=$(git ls-remote --tags "$URL.git" \
    | grep -o 'refs/tags/[0-9]*\.[0-9]*\.[0-9]*$' \
    | sed 's|refs/tags/||' \
    | sort -V \
    | tail -1)
[[ -n "$TAG" ]] || die "Failed to detect the latest tag"
VERSION=${TAG#v}
ok "nushell ${VERSION}"

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build cargo rust gcc openssl-devel sqlite-devel

info "Downloading nushell ${TAG}..."
fetch_tarball "$URL/archive/refs/tags/${TAG}.tar.gz" "$WORKDIR/src.tar.gz"
describe_rpm nushell "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/nushell-${VERSION}"
[[ -f "$SRC/Cargo.toml" ]] || die "Unexpected archive layout"

info "Building nushell..."
export CARGO_HOME="$WORKDIR/cargo-home" CARGO_TARGET_DIR="$WORKDIR/target"
cargo build --release --locked --manifest-path "$SRC/Cargo.toml" -p nu --bin nu
BINARY="$CARGO_TARGET_DIR/release/nu"
[[ -x "$BINARY" ]] || die "nushell was not built"

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
spec_from "$(dirname "${BASH_SOURCE[0]}")/nushell.spec" "$RPMBUILD/SPECS/nushell.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    upstream_url="${URL}" \
    binary="${BINARY}" \
    src_dir="${SRC}" \
    changelog_date="${CHANGELOG_DATE}"

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/nushell.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "nushell-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
