#!/bin/bash
# =============================================================================
#  wm-hyprland/build.sh  —  Anarchy's Hyprland stack, and collar built for it
#
#  Republishes the Hyprland stack from the lionheartp/Hyprland COPR and the
#  JetBrains Mono Nerd Font from Terra, and builds collar (Anarchy's titlebar
#  plugin) from the Anarchy repo. A Hyprland plugin loads only into the exact
#  Hyprland it was compiled against, so collar is built here, against this
#  COPR's hyprland-devel, requires that exact build, and moves with it.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"
source "$SCRIPT_DIR/../.github/scripts/anarchy-src.sh"

ANARCHY_COMMIT=e9665bb4ce302db4f1cd9a6d5905983f5af75511
RELEASE=1

# Everything the stack pulls from the COPR on a Mink base; the rest comes from
# Fedora.
COPR_PACKAGES=(
    hyprland hyprutils hyprlang hyprcursor hyprgraphics hyprwire aquamarine
    hyprtoolkit hyprland-guiutils xdg-desktop-portal-hyprland hyprpicker
    hyprsunset uwsm quickshell gpu-screen-recorder
)
TERRA_PACKAGES=(jetbrainsmono-nerd-fonts)

info() { echo "[•] $*"; }
ok()   { echo "[✓] $*"; }
die()  { echo "[✗] $*" >&2; exit 1; }

if ! (( NVR_MODE )); then
    rm -rf /root
    mkdir -p /root/
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Repos
# =============================================================================
info "Installing dnf5-plugins..."
dnf install -y dnf5-plugins --setopt=install_weak_deps=False -q

info "Enabling COPR..."
dnf copr enable -y lionheartp/Hyprland

info "Adding Terra repo..."
dnf install -y --nogpgcheck \
    --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' \
    terra-release -q
dnf reinstall -y terra-release -q
dnf makecache --refresh -q
ok "Repos ready"

# 2 — collar's version: its VERSION file, the pinned commit, and the exact
#     Hyprland build it is compiled against
# =============================================================================
info "Fetching collar at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" collar
COLLAR_SRC="$WORKDIR/anarchy/collar"
COLLAR_VERSION=$(< "$COLLAR_SRC/VERSION")
SNAPSHOT=$(anarchy_snapshot "$WORKDIR/anarchy")

HYPRLAND_EVR=$(dnf repoquery -q --latest-limit=1 --arch x86_64 --qf '%{version}-%{release}\n' hyprland | tail -1)
[[ -n "$HYPRLAND_EVR" ]] || die "Could not resolve hyprland in the COPR"
HYPRLAND_VR="${HYPRLAND_EVR%$NVR_DIST}"
COLLAR_RELEASE="${RELEASE}.hypr${HYPRLAND_VR//-/_}.${SNAPSHOT}.mink"
ok "collar ${COLLAR_VERSION}-${COLLAR_RELEASE} for hyprland ${HYPRLAND_EVR}"

if (( NVR_MODE )); then
    emit_dnf_urls "${COPR_PACKAGES[@]}" "${TERRA_PACKAGES[@]}"
    emit_nvr collar "$COLLAR_VERSION" "$COLLAR_RELEASE" "$NVR_ARCH"
    nvr_done
fi

# 3 — Republish
# =============================================================================
info "Downloading packages..."
dnf download "${COPR_PACKAGES[@]}" "${TERRA_PACKAGES[@]}" \
    --destdir /output \
    --arch x86_64 --arch noarch \
    -q

# Strip epoch prefix (e.g. xdg-desktop-portal-hyprland-1:1.5.0 → -1-1.5.0)
for f in /output/*.rpm; do
    [[ -f "$f" ]] || continue
    base=${f##*/}
    clean=${base//:/-}
    clean=${clean//^/-}
    [[ "$base" != "$clean" ]] && mv -- "$f" "/output/$clean"
done

# 4 — collar
# =============================================================================
info "Installing collar's build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build cmake gcc-c++ pkgconf-pkg-config \
    "hyprland-devel = ${HYPRLAND_EVR}" hyprgraphics-devel \
    libdrm-devel libinput-devel systemd-devel pixman-devel \
    wayland-devel libxkbcommon-devel

info "Building collar..."
cmake -S "$COLLAR_SRC" -B "$WORKDIR/collar-build" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr
cmake --build "$WORKDIR/collar-build" -j"$(nproc)"
DESTDIR="$WORKDIR/collar-stage" cmake --install "$WORKDIR/collar-build"
[[ -f "$WORKDIR/collar-stage/usr/lib/collar/collar.so" ]] || die "collar.so was not installed"

RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/collar.spec" <<SPEC
%global debug_package %{nil}

Name:           collar
Version:        ${COLLAR_VERSION}
Release:        ${COLLAR_RELEASE}%{?dist}
Summary:        Titlebars for floating windows in Anarchy's Hyprland
License:        BSD-3-Clause AND MIT
URL:            https://github.com/itzNOELdev/anarchy/tree/main/collar
Requires:       hyprland = ${HYPRLAND_EVR}

%description
collar is the Hyprland plugin that draws titlebars on Anarchy's floating
windows. It is Anarchy's copy of omarchy-hyprland-titlebars, and loads only
into the Hyprland build it was compiled against.

%install
install -Dm755 "$WORKDIR/collar-stage/usr/lib/collar/collar.so" %{buildroot}/usr/lib/collar/collar.so
install -Dm644 "$COLLAR_SRC/LICENSE" %{buildroot}/usr/share/licenses/collar/LICENSE
install -Dm644 "$COLLAR_SRC/LICENSE.MIT" %{buildroot}/usr/share/licenses/collar/LICENSE.MIT

%files
%dir /usr/lib/collar
/usr/lib/collar/collar.so
%license /usr/share/licenses/collar/LICENSE
%license /usr/share/licenses/collar/LICENSE.MIT

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${COLLAR_VERSION}-${COLLAR_RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/collar.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "collar-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "collar RPM not found after build"
cp "$RPM_FILE" /output/
rpm -qp --requires "$RPM_FILE"

ok "All RPMs ready:"
ls /output/*.rpm
