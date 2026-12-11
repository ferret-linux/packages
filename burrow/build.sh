#!/bin/bash
# =============================================================================
#  burrow/build.sh  —  Anarchy's screensaver
#
#  Built from the burrow folder of the Anarchy repo at the pinned commit, with
#  the dook folder beside it: burrow compiles dook's text effects in as a
#  library, so dook needs no package of its own. burrow is Anarchy's copy of
#  omarchy-screensaver, and dook its copy of ttfx.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"
source "$SCRIPT_DIR/../.github/scripts/anarchy-src.sh"

ANARCHY_COMMIT=e9665bb4ce302db4f1cd9a6d5905983f5af75511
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
info "Fetching burrow and dook at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" burrow dook
SRC="$WORKDIR/anarchy/burrow"
VERSION=$(sed -n 's/^version *= *"\(.*\)"/\1/p' "$SRC/Cargo.toml" | head -1)
[[ -n "$VERSION" ]] || die "Could not read burrow's version from Cargo.toml"
FULL_RELEASE="${RELEASE}.$(anarchy_snapshot "$WORKDIR/anarchy").mink"
ok "burrow ${VERSION}-${FULL_RELEASE}"

emit_nvr burrow "$VERSION" "$FULL_RELEASE" "$NVR_ARCH"
nvr_done

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build cargo rust gcc pkgconf-pkg-config \
    wayland-devel libxkbcommon-devel fontconfig-devel

info "Building burrow..."
export CARGO_HOME="$WORKDIR/cargo-home" CARGO_TARGET_DIR="$WORKDIR/target"
cargo build --release --locked --manifest-path "$SRC/Cargo.toml"
BINARY="$CARGO_TARGET_DIR/release/burrow"
[[ -x "$BINARY" ]] || die "burrow was not built"

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/burrow.spec" <<SPEC
%global debug_package %{nil}

Name:           burrow
Version:        ${VERSION}
Release:        ${FULL_RELEASE}%{?dist}
Summary:        Terminal-art screensaver for Anarchy's Hyprland desktop
License:        MIT
URL:            https://github.com/itzNOELdev/anarchy/tree/main/burrow
Requires:       fontconfig

%description
burrow is the screensaver Anarchy runs when idle: it draws text effects over
every monitor on Wayland. It is Anarchy's copy of omarchy-screensaver, with
dook, Anarchy's copy of ttfx, compiled in.

%install
install -Dm755 "${BINARY}" %{buildroot}/usr/bin/burrow
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/burrow/LICENSE
install -Dm644 "$WORKDIR/anarchy/dook/LICENSE" %{buildroot}/usr/share/licenses/burrow/dook-LICENSE
install -Dm644 "$WORKDIR/anarchy/dook/NOTICE" %{buildroot}/usr/share/licenses/burrow/dook-NOTICE
install -Dm644 "$SRC/README.md" %{buildroot}/usr/share/doc/burrow/README.md

%files
/usr/bin/burrow
%license /usr/share/licenses/burrow/LICENSE
%license /usr/share/licenses/burrow/dook-LICENSE
%license /usr/share/licenses/burrow/dook-NOTICE
%doc /usr/share/doc/burrow/README.md

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${FULL_RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/burrow.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "burrow-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
