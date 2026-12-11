#!/bin/bash
# =============================================================================
#  herdr/build.sh  —  terminal workspace manager for coding agents
#
#  Built from upstream's release tag unchanged, with Fedora's Cargo and Zig.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"

VERSION=0.9.5
RELEASE=1.mink
URL=https://github.com/herdrdev/herdr

info() { echo "[•] $*"; }
ok()   { echo "[✓] $*"; }
die()  { echo "[✗] $*" >&2; exit 1; }

emit_nvr herdr "$VERSION" "$RELEASE" "$NVR_ARCH"
nvr_done

rm -rf /root
mkdir -p /root/

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Source
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False rpm-build cargo rust gcc zig

info "Downloading herdr ${VERSION}..."
curl -fsSL "$URL/archive/refs/tags/v${VERSION}.tar.gz" -o "$WORKDIR/src.tar.gz"
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/herdr-${VERSION}"
[[ -f "$SRC/Cargo.toml" ]] || die "Unexpected archive layout"

# 2 — Build
# =============================================================================
info "Building herdr..."
export CARGO_HOME="$WORKDIR/cargo-home" CARGO_TARGET_DIR="$WORKDIR/target"
export ZIG="$(command -v zig)" ZIG_GLOBAL_CACHE_DIR="$WORKDIR/zig-cache"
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
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/herdr.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "herdr-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
