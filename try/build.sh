#!/bin/bash
# =============================================================================
#  try/build.sh  —  quick experiment directories, from tobi/try
#
#  Packages upstream's Ruby script and its two libraries from the release tag,
#  unchanged.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

URL=https://github.com/tobi/try
# try tags its releases without publishing them as GitHub releases.
VERSION=$(git_latest_tag "$URL.git")

# /root is a dangling symlink to var/roothome in fedora-bootc: replace it

# with a real directory, for the tools that write to $HOME.

# shellcheck disable=SC2114

rm -rf /root
mkdir -p /root/

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Source
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build

info "Downloading try ${VERSION}..."
fetch_tarball "$URL/archive/refs/tags/v${VERSION}.tar.gz" "$WORKDIR/src.tar.gz"
describe_rpm try "$VERSION" noarch
describe_done
RELEASE=$(mink_release)
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/try-${VERSION}"
for f in try.rb lib/tui.rb lib/fuzzy.rb LICENSE; do
    [[ -f "$SRC/$f" ]] || die "Missing $f in the release"
done

# 2 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/try.spec" <<SPEC
Name:           try
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Fresh, dated directories for quick experiments
License:        MIT
URL:            ${URL}
BuildArch:      noarch
Requires:       ruby

%description
try makes a dated directory for each experiment and finds old ones again
with fuzzy search, so throwaway code has somewhere to live.

%install
install -Dm755 "$SRC/try.rb" %{buildroot}/usr/lib/try/try.rb
install -Dm644 "$SRC/lib/tui.rb" %{buildroot}/usr/lib/try/lib/tui.rb
install -Dm644 "$SRC/lib/fuzzy.rb" %{buildroot}/usr/lib/try/lib/fuzzy.rb
install -d %{buildroot}/usr/bin
ln -s /usr/lib/try/try.rb %{buildroot}/usr/bin/try
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/try/LICENSE

%files
/usr/bin/try
/usr/lib/try
%license /usr/share/licenses/try/LICENSE

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/try.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "try-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
