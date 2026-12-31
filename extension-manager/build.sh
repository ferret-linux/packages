#!/bin/bash
# =============================================================================
#  extension-manager/build.sh
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

NAME=extension-manager

WORKDIR="/tmp/extension-manager-build"
STAGING="$WORKDIR/staging"
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$WORKDIR"

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

# 1 — Install build dependencies
# =============================================================================
info "Installing build dependencies..."
dnf install -y --setopt=install_weak_deps=False -q git
build_deps gcc meson rpm-build gettext blueprint-compiler \
    gtk4-devel glycin-gtk4-devel libadwaita-devel json-glib-devel \
    libsoup3-devel libxml2-devel glib2-devel desktop-file-utils
ok "Dependencies installed"

# 2 — Detect latest stable tag
# =============================================================================
info "Detecting latest stable tag..."
TAG=$(git ls-remote --tags https://github.com/mjakeman/extension-manager.git \
    | grep -o 'refs/tags/[^^{}]*$' \
    | sed 's|refs/tags/||' \
    | sort -V \
    | tail -1)

[[ -n "$TAG" ]] || die "Failed to detect latest tag"

VERSION=${TAG#v}
[[ -n "$VERSION" ]] || die "Failed to strip version from tag $TAG"

ok "Tag: $TAG"
ok "Version: $VERSION"

describe_git_tag https://github.com/mjakeman/extension-manager.git "$TAG"
describe_rpm "$NAME" "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)

# 3 — Clone source
# =============================================================================
info "Cloning extension-manager at $TAG..."
git clone --depth 1 --branch "$TAG" \
    https://github.com/mjakeman/extension-manager.git \
    "$WORKDIR/src"
ok "Source cloned"

# 4 — Build
# =============================================================================
info "Configuring with meson..."
meson setup "$WORKDIR/build" "$WORKDIR/src" \
    --prefix=/usr \
    -Dbacktrace=false \
    --buildtype=release

info "Compiling..."
meson compile -C "$WORKDIR/build"

info "Installing to staging..."
mkdir -p "$STAGING"
DESTDIR="$STAGING" meson install -C "$WORKDIR/build"
ok "Build complete"

# — Generate exact file list from staging
FILES_LIST=$(find "$STAGING" -not -type d | sed "s|^$STAGING||")

# 5 — Write spec
# =============================================================================
info "Writing spec..."
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

spec_from "$(dirname "${BASH_SOURCE[0]}")/extension-manager.spec" "$RPMBUILD/SPECS/extension-manager.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    stage_dir="${STAGING}" \
    files_list="${FILES_LIST}" \
    changelog_date="${CHANGELOG_DATE}" \
    upstream_tag="${TAG}"

# 6 — Build RPM
# =============================================================================
info "Building RPM..."
rpmbuild \
    --define "_topdir $RPMBUILD" \
    -bb "$RPMBUILD/SPECS/extension-manager.spec" \
    2>&1

RPM_FILE=$(find "$RPMBUILD/RPMS" -name "extension-manager-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"

cp "$RPM_FILE" /output/

# 7 — Sanitize filename & summarize
# =============================================================================
for f in /output/*.rpm; do
    [[ -f "$f" ]] || continue
    base=${f##*/}
    clean=${base//:/-}
    clean=${clean//^/-}
    [[ "$base" != "$clean" ]] && mv -- "$f" "/output/$clean"
done

ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --info "/output/$(basename "$RPM_FILE")"
rpm -qp --list "/output/$(basename "$RPM_FILE")"