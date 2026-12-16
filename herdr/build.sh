#!/bin/bash
# =============================================================================
#  herdr/build.sh  —  terminal workspace manager for coding agents
#
#  Built from upstream's release tag unchanged, with Fedora's Cargo and Zig.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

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
cat > "$RPMBUILD/SPECS/herdr.spec" <<SPEC
%global debug_package %{nil}

Name:           herdr
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Terminal workspace manager for coding agents
License:        Apache-2.0
URL:            ${URL}

%description
herdr runs coding agents side by side in terminal workspaces, and shows which
of them are working, waiting or done.

%install
install -Dm755 "${BINARY}" %{buildroot}/usr/bin/herdr
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/herdr/LICENSE

%files
/usr/bin/herdr
%license /usr/share/licenses/herdr/LICENSE

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/herdr.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "herdr-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
