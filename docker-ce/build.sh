#!/bin/bash
# =============================================================================
#  docker-ce/build.sh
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

# 1 — Docker CE repo
# =============================================================================
info "Adding Docker CE repo..."
dnf install -y dnf5-plugins --setopt=install_weak_deps=False -q
dnf config-manager addrepo --from-repofile=https://download.docker.com/linux/fedora/docker-ce.repo
dnf config-manager setopt docker-ce-stable.enabled=1
dnf --refresh makecache -q
ok "Docker CE repo added"

# 2 — Republish
# =============================================================================
republish_dnf docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
describe_done

ok "RPMs ready:"
ls -lh /output/*.rpm
