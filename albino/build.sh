#!/bin/bash
# =============================================================================
#  albino/build.sh  —  Anarchy's theme maker
#
#  Built from the albino folder of the Anarchy repo at the pinned commit.
#  albino is Anarchy's copy of Omarchy's Aether: a Wails app, so a Go binary
#  with its Svelte frontend embedded. The image updates it; it has no updater
#  of its own. Its two shell plugins ship under /usr/share/albino, and
#  albino-install-anarchy-plugins adds them to a user's shell.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"
source "$SCRIPT_DIR/../.github/scripts/anarchy-src.sh"

ANARCHY_COMMIT=606feb5814e3be0b12a761a425eaf0526f078b8d
RELEASE=1

info() { echo "[•] $*"; }
ok()   { echo "[✓] $*"; }
die()  { echo "[✗] $*" >&2; exit 1; }

if ! (( NVR_MODE )); then
    rm -rf /root
    mkdir -p /root/
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Source and version
# =============================================================================
info "Fetching albino at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" albino
SRC="$WORKDIR/anarchy/albino"
VERSION=$(< "$SRC/VERSION")
FULL_RELEASE="${RELEASE}.$(anarchy_snapshot "$WORKDIR/anarchy").mink"
ok "albino ${VERSION}-${FULL_RELEASE}"

emit_nvr albino "$VERSION" "$FULL_RELEASE" "$NVR_ARCH"
nvr_done

# 2 — Build
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build golang gcc pkgconf-pkg-config nodejs-npm \
    gtk3-devel webkit2gtk4.1-devel

info "Building albino..."
# The version the frontend shows, as upstream's release CI stamps it.
(cd "$SRC/frontend" && npm version "$VERSION" --no-git-tag-version --allow-same-version >/dev/null \
    && npm ci --no-audit --no-fund && npm run build)
# What the Wails CLI's build runs: the desktop, production build against
# WebKitGTK 4.1.
(cd "$SRC" && CGO_ENABLED=1 go build -trimpath -buildmode=pie \
    -tags desktop,production,webkit2_41 \
    -ldflags "-s -w -X albino/cli.Version=${VERSION}" \
    -o "$WORKDIR/albino" .)
STAGE="$WORKDIR/stage"
install -Dm755 "$WORKDIR/albino" "$STAGE/usr/bin/albino"
install -Dm644 "$SRC/org.anarchy.albino.desktop" "$STAGE/usr/share/applications/org.anarchy.albino.desktop"
install -Dm644 "$SRC/org.anarchy.albino.url-handler.desktop" "$STAGE/usr/share/applications/org.anarchy.albino.url-handler.desktop"
install -Dm644 "$SRC/assets/albino-icon-512.png" "$STAGE/usr/share/icons/hicolor/512x512/apps/albino.png"
install -d "$STAGE/usr/share/albino/anarchy-plugins"
cp -a "$SRC/contrib/quickshell/wallpapers" "$SRC/contrib/quickshell/blueprints" "$STAGE/usr/share/albino/anarchy-plugins/"
install -Dm755 "$SRC/contrib/quickshell/install.sh" "$STAGE/usr/bin/albino-install-anarchy-plugins"
install -Dm644 "$SRC/LICENSE" "$STAGE/usr/share/licenses/albino/LICENSE"
install -Dm644 "$SRC/README.md" "$STAGE/usr/share/doc/albino/README.md"
[[ -x "$STAGE/usr/bin/albino" ]] || die "albino was not installed"

# Every staged file, and the directories no installed package already owns.
FILES=$(cd "$STAGE" && find . \( -type f -o -type l \) | sed 's|^\.||' | sort)
DIRS=$(cd "$STAGE" && find . -mindepth 1 -type d | sed 's|^\.||' | sort \
    | while read -r d; do rpm -qf "$d" >/dev/null 2>&1 || echo "%dir $d"; done)

# 3 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/albino.spec" <<SPEC
%global debug_package %{nil}

Name:           albino
Version:        ${VERSION}
Release:        ${FULL_RELEASE}%{?dist}
Summary:        Anarchy's theme maker
License:        MIT
URL:            https://github.com/itzNOELdev/anarchy/tree/main/albino
Requires:       hicolor-icon-theme
Requires:       xdg-utils

%description
albino makes Anarchy themes: it pulls a palette from a wallpaper, lets
you adjust every color and writes a complete theme. It is Anarchy's copy
of Omarchy's Aether.

%install
cp -a "$STAGE/." %{buildroot}/

%files
${DIRS}
${FILES}

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${FULL_RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/albino.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "albino-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
rpm -qp --list "$RPM_FILE"
