#!/bin/bash
# =============================================================================
#  wm-noctalia/build.sh
# =============================================================================
set -euo pipefail

# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

if [[ $MODE == "build" ]]; then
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
dnf install -y --nogpgcheck \
    --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' \
    terra-release -q
dnf reinstall -y terra-release -q
dnf makecache --refresh -q
ok "Terra repo added"

# 2 — Republish
# =============================================================================
republish_dnf mangowm noctalia-greeter satty nwg-look xcur2png
describe_done

ok "All RPMs ready:"
ls /output/*.rpm
