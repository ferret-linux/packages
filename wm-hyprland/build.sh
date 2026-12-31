#!/bin/bash
# =============================================================================
#  wm-hyprland/build.sh  —  Reynard's Hyprland stack
#
#  Republishes the Hyprland stack from the lionheartp/Hyprland COPR and the
#  JetBrains Mono Nerd Font from Terra. collar, the titlebar plugin built
#  against this COPR's exact hyprland-devel, is packaged from the reynard
#  repo (collar/packaging/build.sh) and rebuilt whenever that moves.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

# Everything the stack pulls from the COPR on a Mink base; the rest comes from
# Fedora.
COPR_PACKAGES=(
    hyprland hyprutils hyprlang hyprcursor hyprgraphics hyprwire aquamarine
    hyprtoolkit hyprland-guiutils xdg-desktop-portal-hyprland hyprpicker
    hyprsunset uwsm quickshell gpu-screen-recorder
)
TERRA_PACKAGES=(jetbrainsmono-nerd-fonts)

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

# 1 — Repos
# =============================================================================
info "Installing dnf5-plugins..."
dnf install -y dnf5-plugins --setopt=install_weak_deps=False -q

info "Enabling COPR..."
dnf copr enable -y lionheartp/Hyprland

info "Adding Terra repo..."
# shellcheck disable=SC2016 # $releasever is expanded by dnf, not bash
dnf install -y --nogpgcheck \
    --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' \
    terra-release -q
dnf reinstall -y terra-release -q
dnf makecache --refresh -q
ok "Repos ready"

# 2 — Republish
# =============================================================================
republish_dnf "${COPR_PACKAGES[@]}" "${TERRA_PACKAGES[@]}"
describe_done

ok "RPMs ready:"
ls /output/*.rpm
