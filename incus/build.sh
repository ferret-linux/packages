#!/bin/bash
# =============================================================================
#  incus/build.sh  —  system containers and virtual machines
#
#  Built from upstream's latest release unchanged, against Fedora's LXC and
#  cowsql: Fedora's is a major version behind. The service files beside this
#  one are Fedora's, plus the ID range containers need.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

URL=https://github.com/lxc/incus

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
ok "incus ${VERSION}"

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build systemd-rpm-macros gcc golang make gettext pkgconf-pkg-config \
    cowsql-devel raft-devel lxc-devel sqlite-devel libacl-devel libcap-devel \
    libseccomp-devel systemd-devel

info "Downloading incus ${TAG}..."
# The release's own archive carries its Go modules.
fetch_tarball "$URL/releases/download/${TAG}/incus-${VERSION}.tar.gz" "$WORKDIR/src.tar.gz"
for package in incus incus-client incus-tools; do
    describe_rpm "$package" "$VERSION" "$NVR_ARCH"
done
describe_done
RELEASE=$(mink_release)
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC=$(find "$WORKDIR" -mindepth 1 -maxdepth 1 -type d -name 'incus-*')
[[ -f "$SRC/go.mod" ]] || die "Unexpected archive layout"

info "Building incus..."
export GOPATH="$WORKDIR/go" GOCACHE="$WORKDIR/go-cache" GOTOOLCHAIN=local GOFLAGS="-mod=vendor -trimpath"
export CGO_LDFLAGS_ALLOW="(-Wl,-wrap,pthread_create)|(-Wl,-z,now)"
STAGE="$WORKDIR/stage"
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
(
    cd "$SRC"
    mkdir -p "$STAGE/usr/bin" "$STAGE/usr/libexec/incus"
    go build -tags libsqlite3 -o "$STAGE/usr/libexec/incus/" ./cmd/incusd ./cmd/incus-user
    go build -tags libsqlite3 -o "$STAGE/usr/bin/" \
        ./cmd/incus ./cmd/fuidshift ./cmd/incus-benchmark ./cmd/lxc-to-incus
    # These two run inside other systems, so they link nothing.
    CGO_ENABLED=0 go build -tags netgo -o "$STAGE/usr/bin/" ./cmd/incus-migrate
    CGO_ENABLED=0 go build -tags agent,netgo -o "$STAGE/usr/bin/" ./cmd/incus-agent
    rm po/zh_Han[st].po  # not locale names glibc knows
    make build-mo
)
INCUS="$STAGE/usr/bin/incus"
INCUSD="$STAGE/usr/libexec/incus/incusd"
for binary in "$INCUS" "$INCUSD"; do
    # v7.8.0 calls itself 7.8.
    reported=$("$binary" --version) || die "$binary doesn't run"
    [[ $VERSION == "$reported" || $VERSION == "$reported.0" ]] || die "$binary is ${reported}, not ${VERSION}"
done

mkdir -p "$STAGE"/usr/share/{man/man1,bash-completion/completions,fish/vendor_completions.d,zsh/site-functions}
"$INCUS" manpage "$STAGE/usr/share/man/man1"
"$INCUSD" manpage "$STAGE/usr/share/man/man1"
"$INCUS" completion bash >"$STAGE/usr/share/bash-completion/completions/incus"
"$INCUS" completion fish >"$STAGE/usr/share/fish/vendor_completions.d/incus.fish"
"$INCUS" completion zsh >"$STAGE/usr/share/zsh/site-functions/_incus"
for catalog in "$SRC"/po/*.mo; do
    language=$(basename "$catalog" .mo)
    install -Dm644 "$catalog" "$STAGE/usr/share/locale/$language/LC_MESSAGES/incus.mo"
done

install -Dm644 -t "$STAGE/usr/lib/systemd/system" "$HERE"/*.service "$HERE"/*.socket
install -Dm644 "$HERE/incus-sysusers.conf" "$STAGE/usr/lib/sysusers.d/incus.conf"
install -Dm644 "$HERE/incus-tmpfiles.conf" "$STAGE/usr/lib/tmpfiles.d/incus.conf"
install -Dm644 "$HERE/incus-sysctl.conf" "$STAGE/usr/lib/sysctl.d/10-incus-inotify.conf"
install -Dm644 "$HERE/incus-dnsmasq.conf" "$STAGE/etc/dnsmasq.d/incus.conf"
install -Dm755 "$HERE/shutdown" "$STAGE/usr/libexec/incus/shutdown"
install -Dm644 "$SRC/COPYING" "$STAGE/usr/share/licenses/incus/COPYING"

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
spec_from "$(dirname "${BASH_SOURCE[0]}")/incus.spec" "$RPMBUILD/SPECS/incus.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    upstream_url="${URL}" \
    stage_dir="${STAGE}" \
    changelog_date="${CHANGELOG_DATE}"

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/incus.spec" 2>&1
for package in incus incus-client incus-tools; do
    RPM_FILE=$(find "$RPMBUILD/RPMS" -name "$package-$VERSION-*.rpm" | head -1)
    [[ -f "$RPM_FILE" ]] || die "$package's RPM not found after build"
    cp "$RPM_FILE" /output/
    ok "RPM ready: /output/$(basename "$RPM_FILE")"
done
