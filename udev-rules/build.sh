#!/bin/bash
set -euo pipefail

# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

if [[ $MODE == "build" ]]; then
    rm -rf /root
    mkdir -p /root/
fi

info "Enabling ublue-os/packages COPR..."
dnf install -y -q dnf5-plugins
dnf copr enable -y ublue-os/packages -q

republish_dnf ublue-os-udev-rules oversteer-udev
describe_done

ls -lh /output
