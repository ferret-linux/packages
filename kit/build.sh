#!/bin/bash
# =============================================================================
#  kit/build.sh  —  tiny mode's background, launcher and status bar
#
#  Builds kit-background, kit-launcher and kit-status from the kit folder of
#  the Anarchy repo at the pinned commit, one RPM each. They are Anarchy's
#  copies of omarchy-tiny-background, -launcher and -status.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"
source "$SCRIPT_DIR/../.github/scripts/anarchy-src.sh"

ANARCHY_COMMIT=e9665bb4ce302db4f1cd9a6d5905983f5af75511
RELEASE=1
PROGRAMS=(background launcher status)

info() { echo "[•] $*"; }
ok()   { echo "[✓] $*"; }
die()  { echo "[✗] $*" >&2; exit 1; }

if ! (( NVR_MODE )); then
    rm -rf /root
    mkdir -p /root/
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Source and versions
# =============================================================================
info "Fetching kit at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" kit
FULL_RELEASE="${RELEASE}.$(anarchy_snapshot "$WORKDIR/anarchy").mink"

declare -A VERSION
for program in "${PROGRAMS[@]}"; do
    VERSION[$program]=$(< "$WORKDIR/anarchy/kit/$program/VERSION")
    ok "kit-$program ${VERSION[$program]}-${FULL_RELEASE}"
    emit_nvr "kit-$program" "${VERSION[$program]}" "$FULL_RELEASE" "$NVR_ARCH"
done
nvr_done

# 2 — Build and package each program
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build make gcc pkgconf-pkg-config \
    wayland-devel wayland-protocols-devel pixman-devel freetype-devel libxkbcommon-devel

declare -A SUMMARY=(
    [background]="Solid-colour background for Anarchy's tiny mode"
    [launcher]="Application launcher for Anarchy's tiny mode"
    [status]="Status bar for Anarchy's tiny mode"
)
# The launcher and the status bar draw text in JetBrains Mono Nerd Font.
declare -A REQUIRES=(
    [background]=""
    [launcher]="Requires:       jetbrainsmono-nerd-fonts"
    [status]="Requires:       jetbrainsmono-nerd-fonts"
)

for program in "${PROGRAMS[@]}"; do
    name="kit-$program"
    src="$WORKDIR/anarchy/kit/$program"
    info "[$name] Building..."
    make -C "$src"
    [[ -x "$src/$name" ]] || die "[$name] was not built"

    RPMBUILD="$WORKDIR/rpmbuild-$program"
    mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
    cat > "$RPMBUILD/SPECS/$name.spec" <<SPEC
%global debug_package %{nil}

Name:           ${name}
Version:        ${VERSION[$program]}
Release:        ${FULL_RELEASE}%{?dist}
Summary:        ${SUMMARY[$program]}
License:        MIT
URL:            https://github.com/itzNOELdev/anarchy/tree/main/kit/${program}
${REQUIRES[$program]}

%description
${name} is part of tiny mode, Anarchy's minimal desktop for low-memory
machines. It is Anarchy's copy of omarchy-tiny-${program}.

%install
install -Dm755 "$src/$name" %{buildroot}/usr/bin/${name}
install -Dm644 "$src/LICENSE" %{buildroot}/usr/share/licenses/${name}/LICENSE

%files
/usr/bin/${name}
%license /usr/share/licenses/${name}/LICENSE

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION[$program]}-${FULL_RELEASE}
- Automated build
SPEC

    rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/$name.spec" 2>&1
    RPM_FILE=$(find "$RPMBUILD/RPMS" -name "$name-*.rpm" | head -1)
    [[ -f "$RPM_FILE" ]] || die "[$name] RPM not found after build"
    cp "$RPM_FILE" /output/
    ok "[$name] RPM ready: /output/$(basename "$RPM_FILE")"
done
