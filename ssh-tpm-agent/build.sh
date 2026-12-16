#!/bin/bash
# =============================================================================
#  ssh-tpm-agent/build.sh  —  SSH agent keeping keys in the TPM
#
#  Built from upstream's latest release tag unchanged with Fedora's Go, with
#  its man pages and the systemd units its own installer writes.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

URL=https://github.com/Foxboron/ssh-tpm-agent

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
ok "ssh-tpm-agent ${VERSION}"

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 2 — Build and stage
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build golang gcc make openssl-devel rubygem-asciidoctor

info "Downloading ssh-tpm-agent ${TAG}..."
fetch_tarball "$URL/archive/refs/tags/${TAG}.tar.gz" "$WORKDIR/src.tar.gz"
describe_rpm ssh-tpm-agent "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/ssh-tpm-agent-${VERSION}"
[[ -f "$SRC/Makefile" ]] || die "Unexpected archive layout"

info "Building ssh-tpm-agent..."
export GOPATH="$WORKDIR/go" GOCACHE="$WORKDIR/go-cache" GOTOOLCHAIN=local GOFLAGS=-mod=readonly
STAGE="$WORKDIR/stage"
make -C "$SRC" all
make -C "$SRC" install PREFIX=/usr DESTDIR="$STAGE"
install -Dm644 "$SRC/LICENSE" "$STAGE/usr/share/licenses/ssh-tpm-agent/LICENSE"
[[ -x "$STAGE/usr/bin/ssh-tpm-agent" ]] || die "ssh-tpm-agent was not installed"
ls -R "$STAGE/usr/lib/systemd"

# rpmbuild compresses man pages after %install, so those match by glob.
FILES=$(cd "$STAGE" && find . \( -type f -o -type l \) | sed 's|^\.||; s|^\(/usr/share/man/.*\)$|\1*|' | sort)

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/ssh-tpm-agent.spec" <<SPEC
%global debug_package %{nil}

Name:           ssh-tpm-agent
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        SSH agent with keys sealed in the TPM
License:        MIT
URL:            ${URL}

%description
ssh-tpm-agent is an SSH agent whose keys are created inside the TPM and never
leave it, with tools to make, add and use them, and to keep host keys there.

%install
cp -a "$STAGE/." %{buildroot}/

%files
${FILES}

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/ssh-tpm-agent.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "ssh-tpm-agent-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
