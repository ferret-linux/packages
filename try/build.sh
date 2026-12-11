#!/bin/bash
# =============================================================================
#  try/build.sh  —  quick experiment directories, from tobi/try
#
#  Packages upstream's Ruby script and its two libraries from the release tag,
#  unchanged.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"

VERSION=1.10.1
RELEASE=1.mink
URL=https://github.com/tobi/try

info() { echo "[•] $*"; }
ok()   { echo "[✓] $*"; }
die()  { echo "[✗] $*" >&2; exit 1; }

emit_nvr try "$VERSION" "$RELEASE" noarch
nvr_done

rm -rf /root
mkdir -p /root/

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Source
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False rpm-build

info "Downloading try ${VERSION}..."
curl -fsSL "$URL/archive/refs/tags/v${VERSION}.tar.gz" -o "$WORKDIR/src.tar.gz"
tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/try-${VERSION}"
for f in try.rb lib/tui.rb lib/fuzzy.rb LICENSE; do
    [[ -f "$SRC/$f" ]] || die "Missing $f in the release"
done

# 2 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/try.spec" <<SPEC
Name:           try
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Fresh, dated directories for quick experiments
License:        MIT
URL:            ${URL}
BuildArch:      noarch
Requires:       ruby

%description
try makes a dated directory for each experiment and finds old ones again
with fuzzy search, so throwaway code has somewhere to live.

%install
install -Dm755 "$SRC/try.rb" %{buildroot}/usr/lib/try/try.rb
install -Dm644 "$SRC/lib/tui.rb" %{buildroot}/usr/lib/try/lib/tui.rb
install -Dm644 "$SRC/lib/fuzzy.rb" %{buildroot}/usr/lib/try/lib/fuzzy.rb
install -d %{buildroot}/usr/bin
ln -s /usr/lib/try/try.rb %{buildroot}/usr/bin/try
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/try/LICENSE

%files
/usr/bin/try
/usr/lib/try
%license /usr/share/licenses/try/LICENSE

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/try.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "try-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
