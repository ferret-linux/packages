#!/bin/bash
# =============================================================================
#  zutils-rs/build.sh  —  builds zync, zrun, zgpu, zfetch
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

WORKDIR="/tmp/zutils-build"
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
info "Installing dependencies..."
if [[ $MODE == "describe" ]]; then
    dnf install -y wget git curl --setopt=install_weak_deps=False -q
else
    dnf install -y rustup rpm-build wget musl-gcc musl-devel musl-filesystem musl-libc-static \
        git \
        --setopt=install_weak_deps=False -q
fi

if [[ $MODE == "build" ]]; then
    # — Install latest Go toolchain
    # =============================================================================
    info "[otter] Installing Go toolchain..."
    GO_VERSION=$(curl -sf https://go.dev/VERSION?m=text | head -1 | sed 's/^go//')
    [[ -n "$GO_VERSION" ]] || die "Failed to detect latest Go version"
    ok "[otter] Go version: $GO_VERSION"

    curl -sf "https://dl.google.com/go/go${GO_VERSION}.linux-amd64.tar.gz" \
        -o /tmp/go.tar.gz
    tar -C /usr/local -xf /tmp/go.tar.gz
    export PATH="/usr/local/go/bin:$PATH"
    GO_VERSION=$(go version)
    ok "[otter] Go installed: $GO_VERSION"

    # 2 — Setup rustup + musl target (once, shared across all packages)
    # =============================================================================
    info "Setting up rustup..."
    rustup-init -y --default-toolchain stable --profile default
    # shellcheck source=/dev/null # written by rustup-init above
    source "$HOME/.cargo/env"
    rustup target add x86_64-unknown-linux-musl
fi

# =============================================================================
if [[ $MODE == "build" ]]; then
    RELEASE=$(mink_release)
fi

#  build_package <name> <summary> <description> <musl: true|false>
# =============================================================================
build_package() {
    local NAME="$1"
    local SUMMARY="$2"
    local DESCRIPTION="$3"
    local USE_MUSL="$4"

    local REPO="https://github.com/zodium-project/${NAME}-rs/archive/refs/heads/stable.tar.gz"
    local PKG_WORKDIR="$WORKDIR/${NAME}"
    local RPMBUILD="$PKG_WORKDIR/rpmbuild"
    local SRC_DIR="$PKG_WORKDIR/${NAME}-rs-stable"

    info "[$NAME] Downloading source..."
    mkdir -p "$PKG_WORKDIR"
    fetch_tarball "$REPO" "$PKG_WORKDIR/stable.tar.gz"
    tar -xf "$PKG_WORKDIR/stable.tar.gz" -C "$PKG_WORKDIR"

    local VERSION
    VERSION=$(grep '^version' "$SRC_DIR/Cargo.toml" \
        | head -1 \
        | sed 's/.*= *"\(.*\)"/\1/')
    [[ -n "$VERSION" ]] || die "[$NAME] Failed to detect version from Cargo.toml"
    info "[$NAME] Version: $VERSION"

    if [[ $MODE == "describe" ]]; then
        describe_rpm "$NAME" "$VERSION" "$NVR_ARCH"
        return 0
    fi

    info "[$NAME] Building binary..."
    cd "$SRC_DIR"
    if [[ "$USE_MUSL" == "true" ]]; then
        cargo build --release --locked --target x86_64-unknown-linux-musl
        local BINARY="$SRC_DIR/target/x86_64-unknown-linux-musl/release/${NAME}"
        local BUILD_ARCH="x86_64"
    else
        cargo build --release --locked
        local BINARY="$SRC_DIR/target/release/${NAME}"
        local BUILD_ARCH="x86_64"
    fi
    BIN_INFO=$(ls -lh "$BINARY")
    ok "[$NAME] Binary built: $BIN_INFO"

    info "[$NAME] Building RPM..."
    mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

    cat > "$RPMBUILD/SPECS/${NAME}.spec" <<SPEC
Name:           ${NAME}
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        ${SUMMARY}
License:        MPL-2.0
BuildArch:      ${BUILD_ARCH}
URL:            https://github.com/zodium-project/${NAME}-rs

%description
${DESCRIPTION}

%install
install -Dm755 "${BINARY}" %{buildroot}/usr/bin/${NAME}

%files
/usr/bin/${NAME}

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

    rpmbuild \
        --define "_topdir $RPMBUILD" \
        -bb "$RPMBUILD/SPECS/${NAME}.spec" \
        2>&1

    local RPM_FILE
    RPM_FILE=$(find "$RPMBUILD/RPMS" -name "${NAME}-*.rpm" | head -1)
    [[ -f "$RPM_FILE" ]] || die "[$NAME] RPM not found after build"

    cp "$RPM_FILE" /output/
    ok "[$NAME] RPM ready: /output/$(basename "$RPM_FILE")"
    rpm -qp --info "/output/$(basename "$RPM_FILE")"
    rpm -qp --list "/output/$(basename "$RPM_FILE")"
}

# 3 — Build all packages
# =============================================================================

build_package "zrun" \
    "Fast TUI shell-script launcher written in Rust" \
    "zrun is a fast, polished TUI shell-script launcher written in Rust.
Compiled as a fully static musl binary with zero external runtime deps." \
    true

build_package "zfetch" \
    "A fast and good looking fetch tool written in Rust" \
    "zfetch is a fast, minimal system fetch tool written in Rust with
multiple built-in themes, TUI configuration, and terminal resizing support." \
    false

# — otter
# =============================================================================
info "[otter] Detecting latest tag..."
OTTER_TAG=$(git ls-remote --tags https://github.com/ferret-linux/otter.git \
    | grep -o 'refs/tags/[^^{}]*$' \
    | sed 's|refs/tags/||' \
    | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
    | sort -V \
    | tail -1)

[[ -n "$OTTER_TAG" ]] || die "[otter] Failed to detect latest tag"
ok "[otter] Tag: $OTTER_TAG"

describe_git_tag https://github.com/ferret-linux/otter.git "$OTTER_TAG"
describe_rpm "otter" "$OTTER_TAG" "$NVR_ARCH"
describe_done

OTTER_WORKDIR="$WORKDIR/otter"
OTTER_RPMBUILD="$OTTER_WORKDIR/rpmbuild"
mkdir -p "$OTTER_WORKDIR"

info "[otter] Cloning at $OTTER_TAG..."
git clone --depth 1 --branch "$OTTER_TAG" \
    https://github.com/ferret-linux/otter.git \
    "$OTTER_WORKDIR/src"
ok "[otter] Source cloned"

info "[otter] Building binary..."
cd "$OTTER_WORKDIR/src/otter"
make build
BIN_INFO=$(ls -lh "$OTTER_WORKDIR/src/otter/bin/otter")
ok "[otter] Binary built: $BIN_INFO"

info "[otter] Building RPM..."
mkdir -p "$OTTER_RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

cat > "$OTTER_RPMBUILD/SPECS/otter.spec" <<SPEC
Name:           otter
Version:        ${OTTER_TAG}
Release:        ${RELEASE}%{?dist}
Summary:        Spin up host-integrated container environments
License:        GPL-3.0-only
BuildArch:      x86_64
URL:            https://github.com/ferret-linux/otter

%description
Otter is a container environment manager for host-integrated containers that
come pre-configured, opinionated, and ready to go. Works with Docker, Podman,
and nerdctl.

%install
install -Dm755 "${OTTER_WORKDIR}/src/otter/bin/otter" %{buildroot}/usr/bin/otter
install -Dm644 "${OTTER_WORKDIR}/src/otter/completions/otter.bash" %{buildroot}/usr/share/bash-completion/completions/otter
install -Dm644 "${OTTER_WORKDIR}/src/otter/completions/otter.zsh"  %{buildroot}/usr/share/zsh/site-functions/_otter
install -Dm644 "${OTTER_WORKDIR}/src/otter/completions/otter.fish" %{buildroot}/usr/share/fish/vendor_completions.d/otter.fish

%files
/usr/bin/otter
/usr/share/bash-completion/completions/otter
/usr/share/zsh/site-functions/_otter
/usr/share/fish/vendor_completions.d/otter.fish

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${OTTER_TAG}-${RELEASE}
- Automated build from tag ${OTTER_TAG}
SPEC

rpmbuild \
    --define "_topdir $OTTER_RPMBUILD" \
    -bb "$OTTER_RPMBUILD/SPECS/otter.spec" \
    2>&1

OTTER_RPM=$(find "$OTTER_RPMBUILD/RPMS" -name "otter-*.rpm" | head -1)
[[ -f "$OTTER_RPM" ]] || die "[otter] RPM not found after build"

cp "$OTTER_RPM" /output/
ok "[otter] RPM ready: /output/$(basename "$OTTER_RPM")"
rpm -qp --info "/output/$(basename "$OTTER_RPM")"
rpm -qp --list "/output/$(basename "$OTTER_RPM")"

for f in /output/*.rpm; do
    [[ -f "$f" ]] || continue
    base=${f##*/}
    clean=${base//:/-}
    clean=${clean//^/-}
    [[ "$base" != "$clean" ]] && mv -- "$f" "/output/$clean"
done

# 4 — Summary
# =============================================================================
info "Final output:"
ls -lh /output/*.rpm
ok "All RPMs ready in /output/"