#!/bin/bash
# =============================================================================
#  hyprland-preview-share-picker/build.sh
#
#  The screen-share picker xdg-desktop-portal-hyprland opens in Anarchy,
#  showing a preview of each window and monitor. Built from upstream unchanged.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"

NAME=hyprland-preview-share-picker
REPO=https://github.com/WhySoBad/hyprland-preview-share-picker.git
# v0.3.1 plus upstream's merged fix #33 (monitors with custom modes no longer
# crash it). Move to the next release tag once there is one.
VERSION=0.3.1
COMMIT=90ee200c6876174e434fefa124a9ce9a721e01b1
RELEASE="1.git${COMMIT:0:7}.mink"

info() { echo "[•] $*"; }
ok()   { echo "[✓] $*"; }
die()  { echo "[✗] $*" >&2; exit 1; }

emit_nvr "$NAME" "$VERSION" "$RELEASE" "$NVR_ARCH"
nvr_done

rm -rf /root
mkdir -p /root/

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Source, with its protocols submodule
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build git-core cargo rust gcc pkgconf-pkg-config \
    gtk4-devel gtk4-layer-shell-devel wayland-devel

info "Cloning at ${COMMIT:0:12}..."
git clone -q "$REPO" "$WORKDIR/src"
git -C "$WORKDIR/src" checkout -q "$COMMIT"
git -C "$WORKDIR/src" submodule update -q --init --recursive

# 2 — Build
# =============================================================================
info "Building..."
export CARGO_HOME="$WORKDIR/cargo-home" CARGO_TARGET_DIR="$WORKDIR/target"
cargo build --release --locked --manifest-path "$WORKDIR/src/Cargo.toml"
BINARY="$CARGO_TARGET_DIR/release/$NAME"
[[ -x "$BINARY" ]] || die "$NAME was not built"
"$BINARY" schema > "$WORKDIR/schema.json"

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/$NAME.spec" <<SPEC
%global debug_package %{nil}

Name:           ${NAME}
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Screen-share picker with window previews for Hyprland
License:        MIT
URL:            https://github.com/WhySoBad/hyprland-preview-share-picker
Requires:       xdg-desktop-portal-hyprland

%description
A picker for xdg-desktop-portal-hyprland that shows a live preview of every
window and monitor offered for screen sharing.

%install
install -Dm755 "${BINARY}" %{buildroot}/usr/bin/${NAME}
install -Dm644 "$WORKDIR/schema.json" %{buildroot}/usr/share/${NAME}/schema.json
install -Dm644 "$WORKDIR/src/LICENSE" %{buildroot}/usr/share/licenses/${NAME}/LICENSE

%files
/usr/bin/${NAME}
%dir /usr/share/${NAME}
/usr/share/${NAME}/schema.json
%license /usr/share/licenses/${NAME}/LICENSE

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/$NAME.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "$NAME-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
