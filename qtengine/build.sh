#!/bin/bash
# =============================================================================
#  qtengine/build.sh  —  qtengine and qtengine-qt5
#
#  The Qt platform theme Anarchy uses to colour Qt apps from KDE colour schemes
#  the theme writes, built from upstream unchanged: qtengine for Qt 6 and
#  qtengine-qt5 for Qt 5, each into Fedora's plugin directory for its Qt.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

URL=https://github.com/kossLAN/qtengine
VERSION=$(gh_latest_release kossLAN/qtengine)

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
build_deps \
    rpm-build cmake gcc-c++ extra-cmake-modules \
    qt6-qtbase-devel qt6-qtbase-private-devel qt6-qtdeclarative-devel \
    kf6-kcolorscheme-devel kf6-kconfig-devel kf6-kiconthemes-devel \
    qt5-qtbase-devel qt5-qtbase-private-devel qt5-qtbase-static qt5-qtquickcontrols2-devel \
    kf5-kconfig-devel kf5-kconfigwidgets-devel kf5-kiconthemes-devel

info "Downloading qtengine ${VERSION}..."
fetch_tarball "$URL/archive/refs/tags/${VERSION}.tar.gz" "$WORKDIR/src.tar.gz"
describe_rpm qtengine "$VERSION" "$NVR_ARCH"
describe_rpm qtengine-qt5 "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/qtengine-${VERSION}"
[[ -f "$SRC/CMakeLists.txt" ]] || die "Unexpected archive layout"

# 2 — Build both, requiring QtQuick Controls (the theme.quickStyle option),
#     which upstream otherwise drops silently when the module is missing
# =============================================================================
JOBS=$(nproc)
for qt in 6 5; do
    other=$(( qt == 6 ? 5 : 6 ))
    info "Building for Qt ${qt}..."
    cmake -S "$SRC" -B "$WORKDIR/build-qt$qt" \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr \
        -DCMAKE_SKIP_INSTALL_RPATH=ON \
        "-DCMAKE_REQUIRE_FIND_PACKAGE_Qt${qt}QuickControls2=ON" \
        "-DBUILD_QT${other}=OFF" \
        "-DQT${qt}_PLUGINDIR=lib64/qt${qt}/plugins"
    cmake --build "$WORKDIR/build-qt$qt" -j"$JOBS"
    DESTDIR="$WORKDIR/stage-qt$qt" cmake --install "$WORKDIR/build-qt$qt"
    name=$([[ $qt == 6 ]] && echo qtengine || echo qtengine-qt5)
    install -Dm644 "$SRC/LICENSE" "$WORKDIR/stage-qt$qt/usr/share/licenses/$name/LICENSE"
done

# 3 — One RPM each
# =============================================================================
build_rpm() {
    local name="$1" qt="$2" summary="$3"
    local stage="$WORKDIR/stage-qt$qt" rpmbuild="$WORKDIR/rpmbuild-$name"
    local files
    files=$(cd "$stage" && find . \( -type f -o -type l \) | sed 's|^\.||' | sort)
    [[ -n "$files" ]] || die "[$name] nothing was installed"

    mkdir -p "$rpmbuild"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
    cat > "$rpmbuild/SPECS/$name.spec" <<SPEC
%global debug_package %{nil}

Name:           ${name}
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        ${summary}
License:        BSD-2-Clause
URL:            ${URL}

%description
qtengine is a Qt platform theme and style configured from one JSON file,
taking its colours from KDE colour schemes.

%install
cp -a "$stage/." %{buildroot}/

%files
${files}

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

    rpmbuild --define "_topdir $rpmbuild" -bb "$rpmbuild/SPECS/$name.spec" 2>&1
    local rpm_file
    rpm_file=$(find "$rpmbuild/RPMS" -name "$name-${VERSION}-*.rpm" | head -1)
    [[ -f "$rpm_file" ]] || die "[$name] RPM not found after build"
    cp "$rpm_file" /output/
    ok "[$name] RPM ready: /output/$(basename "$rpm_file")"
    rpm -qp --list "$rpm_file"
}

build_rpm qtengine 6 "Configurable Qt 6 platform theme using KDE colour schemes"
build_rpm qtengine-qt5 5 "Configurable Qt 5 platform theme using KDE colour schemes"
