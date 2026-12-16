#!/bin/bash
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

if [[ $MODE == "build" ]]; then
    find /root -mindepth 1 -delete
fi

info "Enabling ublue-os/packages COPR..."
dnf install -y -q dnf5-plugins
dnf copr enable -y ublue-os/packages -q

republish_dnf ublue-os-udev-rules oversteer-udev
describe_done

ls -lh /output
