#!/usr/bin/env bash
# Shared RPM filename sanitizer — used by lib.sh's descriptions and by the
# workflow's sanitize step so both sides always agree on asset names.

sanitize_rpm_name() {
    local name
    name=$(sed -e 's/^[0-9]*://' -e 's/-[0-9]*:/-/' -e 's/\^/-/g' <<<"$1")
    printf '%s' "$name"
}
