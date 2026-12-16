#!/bin/bash
# =============================================================================
#  prime-run/build.sh
#
#  prime-run is a tiny Terra helper that launches apps on the discrete GPU.
#  Terra isn't allowed as an image repo, so republish it into Ferret's repo
#  at build time like the other Terra-sourced packages.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

if [[ $MODE == "build" ]]; then
    find /root -mindepth 1 -delete
fi

# 1 — Terra (build-time only)
# =============================================================================
info "Adding Terra repo (build-time only)..."
dnf install -y --setopt=install_weak_deps=False -q dnf5-plugins
# shellcheck disable=SC2016 # $releasever is expanded by dnf, not bash
dnf install -y --nogpgcheck \
    --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' \
    terra-release -q
dnf reinstall -y terra-release -q
dnf makecache --refresh -q
ok "Terra repo ready"

# 2 — Republish
# =============================================================================
republish_dnf prime-run
describe_done

ok "RPM ready:"
ls -lh /output/*.rpm
