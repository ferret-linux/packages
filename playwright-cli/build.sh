#!/bin/bash
# =============================================================================
#  playwright-cli/build.sh  —  Playwright's command line for coding agents
#
#  Installs the npm package @playwright/cli under /usr/lib/node_modules at
#  build time, unchanged; the image has no npm route. Browser downloads are
#  skipped: it drives a browser already installed.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

VERSION=$(npm_latest @playwright/cli)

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
describe_source "npm:@playwright/cli@${VERSION}"
describe_rpm playwright-cli "$VERSION" noarch
describe_done
RELEASE=$(mink_release)

STAGE="$WORKDIR/stage"
info "Installing @playwright/cli ${VERSION}..."
# --ignore-scripts keeps Playwright from downloading browsers.
npm install --global --ignore-scripts --omit=dev --no-audit --no-fund \
    --cache "$WORKDIR/npm-cache" --prefix "$STAGE/usr" "@playwright/cli@${VERSION}"
MODULE="$STAGE/usr/lib/node_modules/@playwright/cli"
[[ -f "$MODULE/playwright-cli.js" ]] || die "@playwright/cli was not installed"

# The image updates this copy, so npm's daily check for a newer release would
# only point at an `npm install -g` that cannot replace it.
rm -f "$STAGE/usr/bin/playwright-cli"
cat > "$STAGE/usr/bin/playwright-cli" <<'WRAPPER'
#!/bin/sh
export NO_UPDATE_NOTIFIER=1
exec /usr/lib/node_modules/@playwright/cli/playwright-cli.js "$@"
WRAPPER
chmod 755 "$STAGE/usr/bin/playwright-cli"

install -Dm644 "$MODULE/LICENSE" "$STAGE/usr/share/licenses/playwright-cli/LICENSE"
CORE="$MODULE/node_modules/playwright-core"
for notice in NOTICE ThirdPartyNotices.txt; do
    [[ -f "$CORE/$notice" ]] && install -Dm644 "$CORE/$notice" "$STAGE/usr/share/licenses/playwright-cli/$notice"
done

# 2 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/playwright-cli.spec" <<SPEC
%global debug_package %{nil}
%global __brp_mangle_shebangs %{nil}

Name:           playwright-cli
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Browser automation from the command line, for coding agents
License:        Apache-2.0
URL:            https://github.com/microsoft/playwright-cli
BuildArch:      noarch
Requires:       nodejs

%description
playwright-cli drives a browser from the command line with Playwright, so a
coding agent can open pages, click, type and take snapshots.

%install
cp -a "$STAGE/." %{buildroot}/

%files
/usr/bin/playwright-cli
/usr/lib/node_modules/@playwright
/usr/share/licenses/playwright-cli

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/playwright-cli.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "playwright-cli-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
