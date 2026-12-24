
#!/bin/bash
# =============================================================================
#  localsend/build.sh — LocalSend, latest upstream RPM, no rebuild
#
#    localsend   Official upstream x86_64 RPM, downloaded and published
#                unchanged as an Anarchy package artifact.
# =============================================================================

set -euo pipefail
shopt -s inherit_errexit

# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

URL=https://github.com/localsend/localsend
API=https://api.github.com/repos/localsend/localsend
WORKDIR=$(mktemp -d /tmp/localsend.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Latest stable release
# =============================================================================
info "Resolving latest LocalSend release..."

curl -fsSL --retry 3 \
    -H 'Accept: application/vnd.github+json' \
    -H 'X-GitHub-Api-Version: 2022-11-28' \
    "$API/releases/latest" -o "$WORKDIR/release.json"

TAG=$(jq -er '.tag_name' "$WORKDIR/release.json")
VERSION=${TAG#v}

[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    die "Unexpected release tag: $TAG"

ASSET_NAME="LocalSend-${VERSION}-linux-x86-64.rpm"

ASSET=$(jq -cer --arg name "$ASSET_NAME" \
    '.assets[] | select(.name == $name)' "$WORKDIR/release.json") ||
    die "No upstream x86_64 RPM found for $TAG"

DOWNLOAD_URL=$(jq -er '.browser_download_url' <<<"$ASSET")
DIGEST=$(jq -er '.digest' <<<"$ASSET")

[[ $DOWNLOAD_URL == "$URL/releases/download/$TAG/$ASSET_NAME" ]] ||
    die "Unexpected upstream asset URL"

[[ $DIGEST =~ ^sha256:[a-fA-F0-9]{64}$ ]] ||
    die "Missing or invalid GitHub SHA-256 digest"

EXPECTED_SHA=${DIGEST#sha256:}

ok "LocalSend $TAG"

# 2 — Dependencies
# =============================================================================
build_deps curl jq rpm

describe_rpm localsend "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)

# 3 — Download upstream RPM
# =============================================================================
UPSTREAM_RPM="$WORKDIR/$ASSET_NAME"

info "Downloading $ASSET_NAME..."

curl -fL --retry 3 --retry-all-errors \
    "$DOWNLOAD_URL" -o "$UPSTREAM_RPM"

ACTUAL_SHA=$(sha256sum "$UPSTREAM_RPM" | awk '{print $1}')

[[ $ACTUAL_SHA == "$EXPECTED_SHA" ]] ||
    die "SHA-256 mismatch: expected $EXPECTED_SHA, got $ACTUAL_SHA"

ok "Upstream RPM checksum verified"

# 4 — Validate package metadata
# =============================================================================
RPM_NAME=$(rpm -qp --qf '%{NAME}' "$UPSTREAM_RPM")
RPM_VERSION=$(rpm -qp --qf '%{VERSION}' "$UPSTREAM_RPM")
RPM_ARCH=$(rpm -qp --qf '%{ARCH}' "$UPSTREAM_RPM")

[[ $RPM_NAME == localsend_app ]] ||
    die "Unexpected upstream package name: $RPM_NAME"

[[ $RPM_VERSION == "$VERSION" ]] ||
    die "RPM version $RPM_VERSION does not match release $VERSION"

[[ $RPM_ARCH == x86_64 ]] ||
    die "Unexpected upstream architecture: $RPM_ARCH"

ok "Upstream RPM metadata validated"

# 5 — Publish unchanged upstream RPM
# =============================================================================
mkdir -p /output
cp "$UPSTREAM_RPM" /output/

rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}  %{SIZE}\n' \
    "$UPSTREAM_RPM"

ok "LocalSend $VERSION RPM ready"
