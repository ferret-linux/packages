#!/bin/bash
# =============================================================================
#  brew-helpers/build.sh — tiny Homebrew lifecycle commands for mink-os
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

NAME=brew-helpers

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

WORKDIR="$(mktemp -d /tmp/brew-helpers-build.XXXXXX)"
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Build dependencies
# =============================================================================
info "Installing build dependencies..."
if [[ $MODE == "describe" ]]; then
    dnf install -y --setopt=install_weak_deps=False -q curl
else
    dnf install -y --setopt=install_weak_deps=False -q \
        rpm-build curl
fi
ok "Build dependencies installed"

RPMBUILD="$WORKDIR/rpmbuild"
SOURCES="$RPMBUILD/SOURCES"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

# 2 — Upstream completion scripts
# =============================================================================
CURL_AUTH=()
[[ -n "${GITHUB_TOKEN:-}" ]] && CURL_AUTH=(-H "Authorization: Bearer ${GITHUB_TOKEN}")

info "Detecting latest Homebrew/brew release..."
TAG="$(curl -fsSL "${CURL_AUTH[@]}" \
    -H 'Accept: application/vnd.github+json' \
    https://api.github.com/repos/Homebrew/brew/releases/latest \
    | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
    | head -1)"
[[ -n "$TAG" ]] || die "Failed to detect Homebrew/brew release tag"
VERSION="${TAG#v}"
[[ -n "$VERSION" ]] || die "Unexpected Homebrew tag format: $TAG"
ok "Homebrew/brew tag: $TAG (version $VERSION)"

RAW="https://raw.githubusercontent.com/Homebrew/brew/${TAG}"
info "Fetching completions..."

curl -fsSL "$RAW/completions/bash/brew"   -o "$SOURCES/bash-completion-brew"
curl -fsSL "$RAW/completions/zsh/_brew"   -o "$SOURCES/zsh-completion-_brew"
curl -fsSL "$RAW/completions/fish/brew.fish" -o "$SOURCES/fish-completion-brew.fish"
describe_git_tag https://github.com/Homebrew/brew.git "$TAG"
describe_rpm "$NAME" "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)

for f in "$SOURCES"/bash-completion-brew \
         "$SOURCES"/zsh-completion-_brew \
         "$SOURCES"/fish-completion-brew.fish; do
    [[ -s "$f" ]] || die "Empty or missing completion file: $f"
done
ok "Completions fetched"

# 3 — Helper scripts (extensionless on disk and in the RPM)
# =============================================================================
info "Staging helper scripts..."
for s in brew-install brew-uninstall brew-upgrade brew-cleanup; do
    [[ -f "$SCRIPT_DIR/$s" ]] || die "Missing helper script: $s"
    install -m755 "$SCRIPT_DIR/$s" "$SOURCES/$s"
done
ok "Helper scripts staged"

# 4 — Inline spec
# =============================================================================
spec_from "$(dirname "${BASH_SOURCE[0]}")/brew-helpers.spec" "$RPMBUILD/SPECS/brew-helpers.spec" \
    pkg_name="${NAME}" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    changelog_date="${CHANGELOG_DATE}"

# 5 — Build
# =============================================================================
info "Building RPM..."
rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/brew-helpers.spec" 2>&1
BUILT="$(find "$RPMBUILD/RPMS" -name 'brew-helpers-*.rpm' -print -quit)"
[[ -f "$BUILT" ]] || die "No binary RPM produced"
cp "$BUILT" /output/
ok "RPM ready: /output/$(basename "$BUILT")"

for f in /output/*.rpm; do
    base=${f##*/}
    clean=${base//:/-}
    clean=${clean//^/-}
    [[ "$base" != "$clean" ]] && mv -- "$f" "/output/$clean"
done

rpm -qp --info /output/brew-helpers-*.rpm
rpm -qp --list /output/brew-helpers-*.rpm
