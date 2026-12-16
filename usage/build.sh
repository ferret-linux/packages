#!/bin/bash
# =============================================================================
#  usage/build.sh  —  the usage CLI, for command-line specs and completions
#
#  Built from upstream's latest release tag unchanged.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

URL=https://github.com/jdx/usage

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
ok "usage ${VERSION}"

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build cargo rust gcc

info "Downloading usage ${TAG}..."
fetch_tarball "$URL/archive/refs/tags/${TAG}.tar.gz" "$WORKDIR/src.tar.gz"
describe_rpm usage "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/usage-${VERSION}"
[[ -f "$SRC/Cargo.toml" ]] || die "Unexpected archive layout"

info "Building usage..."
export CARGO_HOME="$WORKDIR/cargo-home" CARGO_TARGET_DIR="$WORKDIR/target"
cargo build --release --locked --manifest-path "$SRC/Cargo.toml" -p usage-cli --bin usage
BINARY="$CARGO_TARGET_DIR/release/usage"
[[ -x "$BINARY" ]] || die "usage was not built"

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/usage.spec" <<SPEC
%global debug_package %{nil}

Name:           usage
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Specification for command-line interfaces, and its CLI
License:        MIT
URL:            ${URL}

%description
usage reads a spec describing a command's arguments and flags, and turns it
into shell completions, documentation and argument parsing.

%install
install -Dm755 "${BINARY}" %{buildroot}/usr/bin/usage
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/usage/LICENSE

%files
/usr/bin/usage
%license /usr/share/licenses/usage/LICENSE

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/usage.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "usage-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
