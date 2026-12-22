#!/bin/bash
# =============================================================================
#  gui-cli/build.sh
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

# 1 — COPRs and vendor repos
# =============================================================================
info "Installing dnf5-plugins..."
dnf install -y dnf5-plugins --setopt=install_weak_deps=False -q

info "Enabling COPRs..."
dnf copr enable -y lilay/topgrade
dnf copr enable -y ublue-os/packages
dnf copr enable -y rivenirvana/morewaita-icon-theme
# Ghostty 1.4.x: the COPR spec builds with Zig 0.17 and ships terminfo,
# shell integrations, completions and desktop extensions in one RPM.
dnf copr enable -y scottames/ghostty
dnf config-manager addrepo -y --from-repofile=https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo
rpm --import https://packages.microsoft.com/keys/microsoft.asc
printf '%s\n' "[code]" "name=Visual Studio Code" "baseurl=https://packages.microsoft.com/yumrepos/vscode" \
    "enabled=1" "autorefresh=1" "type=rpm-md" "gpgcheck=1" "gpgkey=https://packages.microsoft.com/keys/microsoft.asc" \
    > /etc/yum.repos.d/vscode.repo

# 2 — From the COPRs
# =============================================================================
republish_dnf bazaar topgrade morewaita-icon-theme ghostty
dnf copr disable -y lilay/topgrade
dnf copr disable -y ublue-os/packages
dnf copr disable -y scottames/ghostty

# 3 — From Terra and the vendor repos
# =============================================================================
info "Adding Terra repo..."
# shellcheck disable=SC2016 # $releasever is expanded by dnf, not bash
dnf install -y --nogpgcheck \
    --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' \
    terra-release -q
dnf reinstall -y terra-release -q
dnf makecache --refresh -q
ok "Terra repo added"

republish_dnf \
    scx-scheds scx-tools brave-origin brave-keyring code starship heroic-games-launcher protonplus hack-nerd-fonts nerdfontssymbolsonly-nerd-fonts \
    noctalia-greeter luciole cardwire \
    yazi zen-browser
describe_done

ok "RPMs ready:"
ls /output/*.rpm
