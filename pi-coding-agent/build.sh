#!/bin/bash
# =============================================================================
#  pi-coding-agent/build.sh  —  the Pi coding agent
#
#  Installs the npm package under /usr/lib/node_modules at build time,
#  unchanged: Fedora's is a major version behind, and leaves out the module
#  that resizes images.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

VERSION=$(npm_latest @earendil-works/pi-coding-agent)

# /root is a dangling symlink to var/roothome in fedora-bootc: replace it

# with a real directory, for the tools that write to $HOME.

# shellcheck disable=SC2114

rm -rf /root
mkdir -p /root/

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Install the package into a staging prefix
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build nodejs npm
describe_source "npm:@earendil-works/pi-coding-agent@${VERSION}"
describe_rpm pi-coding-agent "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)

STAGE="$WORKDIR/stage"
info "Installing Pi ${VERSION}..."
npm install --global --ignore-scripts --omit=dev --no-audit --no-fund \
    --cache "$WORKDIR/npm-cache" --prefix "$STAGE/usr" "@earendil-works/pi-coding-agent@${VERSION}"
MODULE="$STAGE/usr/lib/node_modules/@earendil-works/pi-coding-agent"
CLI=$(readlink -f "$STAGE/usr/bin/pi")
[[ $CLI == "$MODULE"/* && -f $CLI ]] || die "Pi was not installed"

# The image updates this copy, so Pi's own check for a newer release would
# only point at an update that cannot replace it.
rm -f "$STAGE/usr/bin/pi"
cat > "$STAGE/usr/bin/pi" <<WRAPPER
#!/bin/sh
export PI_SKIP_VERSION_CHECK=1
exec /usr/bin/node ${CLI#"$STAGE"} "\$@"
WRAPPER
chmod 755 "$STAGE/usr/bin/pi"
reported=$(node "$CLI" --version 2>&1) || die "Pi doesn't run"
[[ $reported == *"$VERSION"* ]] || die "Pi is ${reported}, not ${VERSION}"

# 2 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
spec_from "$(dirname "${BASH_SOURCE[0]}")/pi-coding-agent.spec" "$RPMBUILD/SPECS/pi-coding-agent.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    stage_dir="${STAGE}" \
    changelog_date="${CHANGELOG_DATE}"

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/pi-coding-agent.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "pi-coding-agent-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
