#!/bin/bash
# =============================================================================
#  Builds an empty replacement RPM for fedora-logos.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

NAME=fedora-logos

WORKDIR="/tmp/fedora-logos-build"
mkdir -p "$WORKDIR"
cd "$WORKDIR"

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

# 1 — Install build dependencies
# =============================================================================
info "Installing dependencies..."
if [[ $MODE == "build" ]]; then
    dnf install -y rpm-build --setopt=install_weak_deps=False -q
fi

# 2 — Get version from the real package in the repos
# =============================================================================
info "Fetching fedora-logos version..."
VERSION=$(dnf info fedora-logos 2>/dev/null \
    | grep -i "^Version" | head -1 | awk '{print $3}')

[[ -n "$VERSION" ]] || die "Could not determine fedora-logos version"
ok "Version: $VERSION"

# Fedora's own build of this version: a rebuild of it gets one of ours.
FEDORA_PKGID=$(dnf_pkgid fedora-logos)
describe_source "dnf:fedora-logos@$FEDORA_PKGID"
describe_rpm "$NAME" "$VERSION" "noarch"
describe_done
RELEASE=$(mink_release)

# 3 — Write spec
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

spec_from "$(dirname "${BASH_SOURCE[0]}")/fedora-logos.spec" "$RPMBUILD/SPECS/fedora-logos.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    changelog_date="${CHANGELOG_DATE}"

# 4 — Build
# =============================================================================
info "Building RPM..."
rpmbuild \
    --define "_topdir $RPMBUILD" \
    -bb "$RPMBUILD/SPECS/fedora-logos.spec" \
    2>&1

RPM_FILE=$(find "$RPMBUILD/RPMS" -name "fedora-logos-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"

cp "$RPM_FILE" /output/

for f in /output/*.rpm; do
    [[ -f "$f" ]] || continue
    base=${f##*/}
    clean=${base//:/-}
    clean=${clean//^/-}
    [[ "$base" != "$clean" ]] && mv -- "$f" "/output/$clean"
done

ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --info "/output/$(basename "$RPM_FILE")"