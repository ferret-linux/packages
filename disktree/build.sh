#!/bin/bash
# =============================================================================
#  disktree/build.sh  —  disk space treemap
#
#  Repackages upstream's x86_64 release binary unchanged, checked against the
#  checksum published beside it.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

URL=https://github.com/tobi/disktree
VERSION=$(gh_latest_release tobi/disktree)

# /root is a dangling symlink to var/roothome in fedora-bootc: replace it

# with a real directory, for the tools that write to $HOME.

# shellcheck disable=SC2114

rm -rf /root
mkdir -p /root/

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Download and verify
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build

ARCHIVE="disktree-${VERSION}-x86_64-linux.tar.gz"
info "Downloading ${ARCHIVE}..."
fetch_tarball "$URL/releases/download/v${VERSION}/${ARCHIVE}" "$WORKDIR/$ARCHIVE"
curl -fsSL "$URL/releases/download/v${VERSION}/${ARCHIVE}.sha256" -o "$WORKDIR/$ARCHIVE.sha256"
describe_rpm disktree "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)
(cd "$WORKDIR" && sha256sum -c "$ARCHIVE.sha256") || die "Checksum mismatch for $ARCHIVE"
tar -xf "$WORKDIR/$ARCHIVE" -C "$WORKDIR"
SRC="$WORKDIR/disktree-${VERSION}-x86_64-linux"
[[ -x "$SRC/disktree" ]] || die "Unexpected archive layout"
sed -e 's|@BINDIR@/||' -e "s|@VERSION@|${VERSION}|" "$SRC/disktree.desktop.in" > "$WORKDIR/disktree.desktop"

# 2 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/disktree.spec" <<SPEC
%global debug_package %{nil}
%global __strip /bin/true

Name:           disktree
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Find what is using a disk, mark what should go, remove it
License:        MIT
URL:            ${URL}
# Loaded at runtime rather than linked.
Requires:       libwayland-client
Requires:       libglvnd-egl
Requires:       vulkan-loader
Requires:       hicolor-icon-theme

%description
disktree scans a volume and draws it as a treemap, so the largest files and
folders are easy to find, mark and remove.

%install
install -Dm755 "$SRC/disktree" %{buildroot}/usr/bin/disktree
install -Dm644 "$WORKDIR/disktree.desktop" %{buildroot}/usr/share/applications/disktree.desktop
install -Dm644 "$SRC/disktree.svg" %{buildroot}/usr/share/icons/hicolor/scalable/apps/disktree.svg
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/disktree/LICENSE
install -Dm644 "$SRC/README.md" %{buildroot}/usr/share/doc/disktree/README.md

%files
/usr/bin/disktree
/usr/share/applications/disktree.desktop
/usr/share/icons/hicolor/scalable/apps/disktree.svg
%license /usr/share/licenses/disktree/LICENSE
%doc /usr/share/doc/disktree/README.md

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/disktree.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "disktree-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
