#!/bin/bash
# =============================================================================
#  nvidia-container-toolkit/build.sh
#
#  Republish NVIDIA's official Container Toolkit RPMs (plus their dependency
#  closure) into Reynard's repo, and build an SELinux policy package from
#  NVIDIA's own dgx-selinux sources. No COPRs, no Terra.
#
#  The upstream package ships `nvidia-cdi-refresh.{service,path}` itself, so
#  there is no longer any need for a hand-rolled CDI service package.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${REYNARD_LIB:?}"

if [[ $MODE == "build" ]]; then
    # /root is a dangling symlink to var/roothome in fedora-bootc: replace it
    # with a real directory, for the tools that write to $HOME.
    # shellcheck disable=SC2114
    rm -rf /root
    mkdir -p /root/
fi

WORKDIR=/tmp/nvidia-container-toolkit-build
rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"
mkdir -p /output

# 1 — Build dependencies
# =============================================================================
info "Installing build dependencies..."
dnf install -y --setopt=install_weak_deps=False -q \
    curl rpm-build dnf-plugins-core dnf5-plugins
ok "Dependencies installed"

# 2 — Official NVIDIA Container Toolkit repo (build-time only)
# =============================================================================
info "Adding NVIDIA Container Toolkit repository..."
# Import the key up front so the repo's repo_gpgcheck=1 doesn't prompt
# interactively during makecache/download in CI.
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey -o "$WORKDIR/nvidia.gpg"
rpm --import "$WORKDIR/nvidia.gpg"
curl -fsSL -o /etc/yum.repos.d/nvidia-container-toolkit.repo \
    https://nvidia.github.io/libnvidia-container/stable/rpm/nvidia-container-toolkit.repo
dnf -y -q makecache
ok "NVIDIA repo ready"

# 3 — Download official RPMs + full runtime dependency closure
# =============================================================================
VERSION=$(dnf repoquery -q --latest-limit=1 --arch x86_64 --qf '%{version}\n' nvidia-container-toolkit | head -1)
[[ -n "$VERSION" ]] || die "Could not determine toolkit version"
ok "Version: $VERSION"

republish_dnf nvidia-container-toolkit nvidia-container-toolkit-base \
    libnvidia-container-tools libnvidia-container1

POLICY="$WORKDIR/nvidia-container.pp"
fetch_tarball https://raw.githubusercontent.com/NVIDIA/dgx-selinux/master/bin/RHEL9/nvidia-container.pp "$POLICY"
describe_rpm nvidia-container-toolkit-selinux "$VERSION" noarch
describe_done
RELEASE=$(mink_release)

for rpm in nvidia-container-toolkit nvidia-container-toolkit-base \
           libnvidia-container-tools libnvidia-container1; do
    found=$(find /output -name "${rpm}-[0-9]*.rpm" -print -quit)
    [[ -n "$found" ]] \
        || die "${rpm} RPM not downloaded"
done
ok "Downloaded 4 official RPMs"

# 4 — SELinux policy from NVIDIA's official dgx-selinux project
# =============================================================================
info "Fetching NVIDIA dgx-selinux policy..."
curl -fsSL -o "$WORKDIR/LICENSE-dgx-selinux" \
    https://raw.githubusercontent.com/NVIDIA/dgx-selinux/master/LICENSE
curl -fsSL -o "$WORKDIR/README-dgx-selinux.md" \
    https://raw.githubusercontent.com/NVIDIA/dgx-selinux/master/README.md
[[ -s "$POLICY" ]] || die "dgx-selinux policy download failed"

info "Building nvidia-container-toolkit-selinux..."
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cp "$POLICY" "$RPMBUILD/SOURCES/nvidia-container.pp"

spec_from "$(dirname "${BASH_SOURCE[0]}")/nvidia-container-toolkit-selinux.spec" "$RPMBUILD/SPECS/nvidia-container-toolkit-selinux.spec" \
    pkg_version="${VERSION}" \
    pkg_release="${RELEASE}"

for src in LICENSE-dgx-selinux README-dgx-selinux.md; do
    cp "$WORKDIR/$src" "$RPMBUILD/SOURCES/$src"
done

rpmbuild \
    --define "_topdir $RPMBUILD" \
    -bb "$RPMBUILD/SPECS/nvidia-container-toolkit-selinux.spec" 2>&1 \
    | grep -vE '^(warning: )?(%source_date_epoch_from_changelog|Wrote:)' || true

RPM_FILE="$(find "$RPMBUILD/RPMS" -name 'nvidia-container-toolkit-selinux-*.rpm' -print -quit)"
[[ -f "$RPM_FILE" ]] || die "SELinux RPM not built"
cp "$RPM_FILE" /output/
ok "SELinux RPM built"

# 5 — Verify + report
# =============================================================================
COUNT="$(find /output -maxdepth 1 -name '*.rpm' | wc -l)"
[[ "$COUNT" -eq 5 ]] || die "Expected 5 RPMs, got $COUNT"
info "Final output:"
for f in /output/*.rpm; do
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$f" 2>/dev/null
done
ok "All 5 RPMs ready in /output/"
