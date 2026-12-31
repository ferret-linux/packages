#!/bin/bash
# =============================================================================
#  homebrew/build.sh — Homebrew, ready for everyone on the computer
#
#  Packs the latest Homebrew with the Ruby it runs on, and the few scripts that
#  put it in place, keep it up to date and let everyone use the one copy.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

NAME=homebrew

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

# 1 — Build dependencies
# =============================================================================
info "Installing build dependencies..."
build_deps rpm-build systemd-rpm-macros git-core curl file tar zstd util-linux
ok "Build dependencies installed"

# 2 — Version
# =============================================================================
info "Detecting latest Homebrew/brew release..."
VERSION=$(gh_latest_release Homebrew/brew)
ok "Homebrew/brew $VERSION"
describe_git_tag https://github.com/Homebrew/brew.git "$VERSION"
describe_rpm "$NAME" "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)

WORKDIR="$(mktemp -d /tmp/homebrew-build.XXXXXX)"
trap 'rm -rf "$WORKDIR"' EXIT
RPMBUILD="$WORKDIR/rpmbuild"
SOURCES="$RPMBUILD/SOURCES"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

# 3 — Homebrew
# =============================================================================
# With its whole history, as `brew update` fetches every tag, and against a copy
# of one commit that would be all of it, on everyone's first install; but without
# old files' contents, which git fetches if it is ever asked for them.
info "Fetching Homebrew $VERSION with its Ruby..."
chmod 755 "$WORKDIR"
# Homebrew won't run as root.
useradd --system --create-home --home-dir "$WORKDIR/home" brewer
PREFIX="$WORKDIR/prefix"
install -d -o brewer "$PREFIX"
as_brewer() { runuser -u brewer -- env HOME="$WORKDIR/home" HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_AUTO_UPDATE=1 "$@"; }
cd "$PREFIX"
as_brewer git -c advice.detachedHead=false clone -q --filter=blob:none --branch "$VERSION" https://github.com/Homebrew/brew.git Homebrew
as_brewer git -C Homebrew checkout -q -B stable
as_brewer mkdir -p bin Cellar
as_brewer ln -s ../Homebrew/bin/brew bin/brew
as_brewer env HOMEBREW_FORCE_VENDOR_RUBY=1 bin/brew vendor-install ruby
[[ -x $PREFIX/Homebrew/Library/Homebrew/vendor/portable-ruby/current/bin/ruby ]] || die "Homebrew's Ruby is missing"
got=$(as_brewer bin/brew --version | head -1)
[[ $got == "Homebrew $VERSION"* ]] || die "Expected Homebrew $VERSION, got: $got"
tar --sort=name --owner=0 --group=0 --numeric-owner -C "$PREFIX" -cf - Homebrew | zstd -q -19 -T0 -o "$SOURCES/homebrew.tar.zst"
ok "Homebrew packed: $(du -h "$SOURCES/homebrew.tar.zst" | cut -f1)"

# 4 — Sources and spec
# =============================================================================
cd "$SCRIPT_DIR"
install -m644 "$PREFIX/Homebrew/LICENSE.txt" "$SOURCES/LICENSE.txt"
install -m644 "$PREFIX/Homebrew/completions/bash/brew" "$SOURCES/bash-completion-brew"
install -m644 "$PREFIX/Homebrew/completions/zsh/_brew" "$SOURCES/zsh-completion-_brew"
install -m644 "$PREFIX/Homebrew/completions/fish/brew.fish" "$SOURCES/fish-completion-brew.fish"
for f in brew brew-repair as-owner look-up setup update brew.env profile.sh homebrew.fish homebrew.sysusers \
    homebrew-setup.service homebrew-update.service homebrew-update.timer 80-homebrew.preset \
    org.reynardlinux.homebrew.policy 49-homebrew.rules 60-homebrew-fonts.conf; do
    cp "$SCRIPT_DIR/$f" "$SOURCES/$f"
done
spec_from "$SCRIPT_DIR/homebrew.spec" "$RPMBUILD/SPECS/homebrew.spec" \
    pkg_name="${NAME}" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}" \
    changelog_date="${CHANGELOG_DATE}"

# 5 — Build
# =============================================================================
info "Building RPM..."
rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/homebrew.spec" 2>&1
BUILT="$(find "$RPMBUILD/RPMS" -name 'homebrew-*.rpm' -print -quit)"
[[ -f "$BUILT" ]] || die "No binary RPM produced"
cp "$BUILT" /output/
ok "RPM ready: /output/$(basename "$BUILT")"

rpm -qp --info /output/homebrew-*.rpm
rpm -qp --list /output/homebrew-*.rpm
