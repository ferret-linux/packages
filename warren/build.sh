#!/bin/bash
# =============================================================================
#  warren/build.sh  —  Anarchy's remote desktop for Hyprland
#
#  Built from the warren folder of the Anarchy repo at the pinned commit.
#  warren is Anarchy's copy of gliff: the viewer, the server it starts over SSH
#  on the remote machine, and the probe that reports a machine's GPU support.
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
info "Fetching warren at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" warren
SRC="$WORKDIR/anarchy/warren"
VERSION=$(sed -n '/^\[workspace.package\]/,/^\[/s/^version *= *"\(.*\)"/\1/p' "$SRC/Cargo.toml" | head -1)
[[ -n "$VERSION" ]] || die "Could not read warren's version from Cargo.toml"
FULL_RELEASE="${RELEASE}.$(anarchy_snapshot "$WORKDIR/anarchy").mink"
ok "warren ${VERSION}-${FULL_RELEASE}"

emit_nvr warren "$VERSION" "$FULL_RELEASE" "$NVR_ARCH"
nvr_done

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build cargo rust gcc gcc-c++ cmake nasm pkgconf-pkg-config \
    gtk4-devel libadwaita-devel libva-devel libdrm-devel mesa-libgbm-devel \
    vulkan-loader-devel wayland-devel libxkbcommon-devel dbus-devel

info "Building warren..."
export CARGO_HOME="$WORKDIR/cargo-home" CARGO_TARGET_DIR="$WORKDIR/target"
cargo build --release --locked --manifest-path "$SRC/Cargo.toml"
for bin in warren warren-server warren-probe; do
    [[ -x "$CARGO_TARGET_DIR/release/$bin" ]] || die "$bin was not built"
done

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/warren.spec" <<SPEC
%global debug_package %{nil}

Name:           warren
Version:        ${VERSION}
Release:        ${FULL_RELEASE}%{?dist}
Summary:        Remote desktop for Hyprland over SSH
License:        MIT AND BSD-2-Clause
URL:            https://github.com/itzNOELdev/anarchy/tree/main/warren
Requires:       openssh-clients
Requires:       hicolor-icon-theme

%description
warren shows the Hyprland session of another machine in a window, needing
nothing between the two but SSH. It encodes on the GPU where both ends can
and falls back to the CPU where they cannot. It is Anarchy's copy of gliff.

%install
for bin in warren warren-server warren-probe; do
    install -Dm755 "$CARGO_TARGET_DIR/release/\$bin" %{buildroot}/usr/bin/\$bin
done
install -Dm644 "$SRC/pkgbuild/warren.desktop" %{buildroot}/usr/share/applications/warren.desktop
install -Dm644 "$SRC/pkgbuild/warren.svg" %{buildroot}/usr/share/icons/hicolor/scalable/apps/warren.svg
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/warren/LICENSE
install -Dm644 "$SRC/NOTICE" %{buildroot}/usr/share/licenses/warren/NOTICE
install -Dm644 "$SRC/README.md" %{buildroot}/usr/share/doc/warren/README.md
install -Dm644 "$SRC/docs/hardware-quirks.md" %{buildroot}/usr/share/doc/warren/hardware-quirks.md

%files
/usr/bin/warren
/usr/bin/warren-server
/usr/bin/warren-probe
/usr/share/applications/warren.desktop
/usr/share/icons/hicolor/scalable/apps/warren.svg
%license /usr/share/licenses/warren/LICENSE
%license /usr/share/licenses/warren/NOTICE
%doc /usr/share/doc/warren/README.md
%doc /usr/share/doc/warren/hardware-quirks.md

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${FULL_RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/warren.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "warren-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
