#!/bin/bash
# =============================================================================
#  kitty/build.sh  —  the GPU terminal
#
#  Built from upstream's latest release unchanged, as one package: Fedora's
#  splits it in four and stays releases behind.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

URL=https://github.com/kovidgoyal/kitty

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

# 1 — Version: the latest release tag
# =============================================================================
if ! command -v git >/dev/null; then
    dnf install -y -q git-core --setopt=install_weak_deps=False
fi
TAG=$(git ls-remote --tags "$URL.git" \
    | grep -o 'refs/tags/v[0-9]*\.[0-9]*\.[0-9]*$' \
    | sed 's|refs/tags/||' \
    | sort -V \
    | tail -1)
[[ -n "$TAG" ]] || die "Failed to detect the latest tag"
VERSION=${TAG#v}
ok "kitty ${VERSION}"

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build gcc golang python3-devel pkgconf-pkg-config ncurses \
    cairo-devel dbus-devel fontconfig-devel harfbuzz-devel lcms2-devel \
    libcanberra-devel libpng-devel libX11-devel libXcursor-devel libXi-devel \
    libXinerama-devel libXrandr-devel libxkbcommon-devel \
    libxkbcommon-x11-devel mesa-libGL-devel openssl-devel pixman-devel \
    simde-devel wayland-devel wayland-protocols-devel xxhash-devel zlib-devel

info "Downloading kitty ${TAG}..."
# The release's own archive carries the manuals ready made.
fetch_tarball "$URL/releases/download/${TAG}/kitty-${VERSION}.tar.xz" "$WORKDIR/src.tar.xz"
fetch_tarball https://github.com/ryanoasis/nerd-fonts/releases/latest/download/NerdFontsSymbolsOnly.tar.xz "$WORKDIR/symbols.tar.xz"
# Its shaders need slangc, which Fedora doesn't have: the version kitty builds
# its own binaries with.
SLANG=$(curl -fsSL --retry 3 "https://raw.githubusercontent.com/kovidgoyal/kitty/${TAG}/bypy/sources.json" \
    | grep -o '"slang [0-9.]*"' | grep -o '[0-9.]*[0-9]') || die "Can't tell which slang kitty uses"
fetch_tarball "https://github.com/shader-slang/slang/releases/download/v${SLANG}/slang-${SLANG}-linux-x86_64.tar.gz" "$WORKDIR/slang.tar.gz"
describe_rpm kitty "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)
tar -xf "$WORKDIR/src.tar.xz" -C "$WORKDIR"
SRC="$WORKDIR/kitty-${VERSION}"
[[ -f "$SRC/setup.py" ]] || die "Unexpected archive layout"

info "Building kitty..."
# kitty ships these symbols itself and looks for them here.
mkdir -p "$SRC/fonts"
tar -xf "$WORKDIR/symbols.tar.xz" -C "$SRC/fonts" SymbolsNerdFontMono-Regular.ttf
mkdir -p "$WORKDIR/slang"
tar -xf "$WORKDIR/slang.tar.gz" -C "$WORKDIR/slang"
(
    cd "$SRC"
    export PATH="$WORKDIR/slang/bin:$PATH"
    export GOPATH="$WORKDIR/go" GOCACHE="$WORKDIR/go-cache" GOTOOLCHAIN=local GOFLAGS=-modcacherw
    python3 setup.py linux-package --libdir-name=lib64 --update-check-interval=0 \
        --ignore-compiler-warnings
)
STAGE="$SRC/linux-package"
for binary in kitty kitten; do
    reported=$("$STAGE/bin/$binary" --version) || die "$binary doesn't run"
    [[ $reported == *"$VERSION"* ]] || die "$binary is ${reported}, not ${VERSION}"
done

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
spec_from "$(dirname "${BASH_SOURCE[0]}")/kitty.spec" "$RPMBUILD/SPECS/kitty.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    upstream_url="${URL}" \
    stage_dir="${STAGE}" \
    src_dir="${SRC}" \
    changelog_date="${CHANGELOG_DATE}"

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/kitty.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "kitty-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
