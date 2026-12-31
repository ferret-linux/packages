#!/bin/bash
# =============================================================================
#  libnccl/build.sh — NVIDIA's NCCL, republished
#
#  NCCL (multi-GPU collectives) speeds up splitting one model across several
#  NVIDIA GPUs in llama-cpp-nvidia. negativo17, where Mink's CUDA comes from,
#  does not ship it, and neither does NVIDIA's Fedora repo; NVIDIA's RHEL 10
#  CUDA repo does, built per CUDA version (release "1+cuda13.5"). Its only
#  dependencies are glibc, libgcc and libstdc++.
#
#  The build picked is the newest one for negativo17's CUDA major version,
#  at or below its minor version, so NCCL never expects a newer CUDA than the
#  one installed, and a CUDA 14 in negativo17 moves NCCL to a +cuda14 build.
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

# 1 — Repos (build-time only)
# =============================================================================
info "Adding negativo17's fedora-nvidia and NVIDIA's RHEL 10 CUDA repos..."
curl -fsSL --retry 3 https://negativo17.org/repos/fedora-nvidia.repo \
    -o /etc/yum.repos.d/fedora-nvidia.repo

# Only NCCL may come from NVIDIA's repo; its key is imported up front so the
# check does not prompt.
NV_REPO=https://developer.download.nvidia.com/compute/cuda/repos/rhel10/x86_64
curl -fsSL --retry 3 "$NV_REPO/CDF6BA43.pub" -o /tmp/nvidia-cuda.pub
rpm --import /tmp/nvidia-cuda.pub
cat >/etc/yum.repos.d/nvidia-cuda-rhel10.repo <<EOF
[nvidia-cuda-rhel10]
name=NVIDIA CUDA (RHEL 10), NCCL only
baseurl=$NV_REPO
enabled=1
gpgcheck=1
gpgkey=file:///tmp/nvidia-cuda.pub
includepkgs=libnccl,libnccl-devel
EOF
dnf -y -q makecache
ok "Repos ready"

# 2 — The NCCL build that matches negativo17's CUDA
# =============================================================================
CUDA_VER=$(dnf repoquery -q --latest-limit=1 --arch x86_64 --repo fedora-nvidia \
    --qf '%{version}\n' cuda-cudart | head -1)
[[ $CUDA_VER =~ ^([0-9]+)\.([0-9]+) ]] || die "cannot read negativo17's CUDA version: '$CUDA_VER'"
CUDA_MAJOR=${BASH_REMATCH[1]} CUDA_MINOR=${BASH_REMATCH[2]}
ok "negativo17 CUDA: $CUDA_VER"

# Every libnccl build for this CUDA major, at or below its minor, newest last.
EVR=$(dnf repoquery -q --arch x86_64 --repo nvidia-cuda-rhel10 \
        --qf '%{version}-%{release}\n' libnccl |
    awk -F'[+]cuda' -v major="$CUDA_MAJOR" -v minor="$CUDA_MINOR" '
        { split($2, v, "."); if (v[1] == major && v[2] + 0 <= minor) print }' |
    sort -V | tail -1)
[[ -n $EVR ]] || die "NVIDIA has no libnccl for CUDA ${CUDA_MAJOR}.x up to ${CUDA_MAJOR}.${CUDA_MINOR}"
ok "libnccl: $EVR"

republish_dnf "libnccl-$EVR" "libnccl-devel-$EVR"
describe_done

for rpm in libnccl libnccl-devel; do
    found=$(find /output -name "${rpm}-[0-9]*.rpm" -print -quit)
    [[ -n "$found" ]] ||
        die "${rpm} RPM not downloaded"
done
COUNT="$(find /output -maxdepth 1 -name '*.rpm' | wc -l)"
[[ $COUNT -eq 2 ]] || die "Expected 2 RPMs, got $COUNT"
for f in /output/*.rpm; do
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$f"
done
ok "libnccl republished"
