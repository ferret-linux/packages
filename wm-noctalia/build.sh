#!/bin/bash
# =============================================================================
#  wm-noctalia/build.sh
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

# 1 — COPR and Terra
# =============================================================================
info "Installing dnf5-plugins..."
dnf install -y dnf5-plugins --setopt=install_weak_deps=False -q

info "Enabling COPRs..."
dnf copr enable -y lionheartp/Hyprland

info "Adding Terra repo..."
terra_repo
ok "Terra repo added"

# 2 — Republish
# =============================================================================
republish_dnf mangowm noctalia-greeter satty nwg-look xcur2png
describe_done

ok "All RPMs ready:"
ls /output/*.rpm
