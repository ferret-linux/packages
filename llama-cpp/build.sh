#!/bin/bash
# =============================================================================
#  llama-cpp/build.sh — llama.cpp, latest stable release, every backend
#
#    llama-cpp         tools (llama, llama-server with its web UI, llama-cli,
#                      llama-bench, ...), libllama, the system ggml, and its
#                      CPU (every x86 level, picked at runtime) and Vulkan
#                      backends in /usr/lib64/ggml
#    llama-cpp-devel   headers, CMake and pkg-config files
#    llama-cpp-nvidia  the CUDA backend, built with NCCL
#
#  Stable releases only (v1.x): the bNNNNN builds are GitHub prereleases,
#  which gh_latest_release skips. The source is a blobless clone of the tag,
#  so llama.cpp's own build info (commit, build number) is right, and the
#  build number names the matching prebuilt web UI.
#
#  CUDA comes from negativo17, as in Mink's images; NCCL from NVIDIA's RHEL 10
#  repo, picked by the same rule as libnccl/build.sh. nvcc 13 needs GCC 15 as
#  its host compiler (Fedora's is 16): cuda-gcc pulls in gcc15-c++.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

URL=https://github.com/ggml-org/llama.cpp
WORKDIR=$(mktemp -d /tmp/llama-cpp.XXXXXX)

# 1 — Repos (build-time only)
# =============================================================================
info "Adding negativo17 and NVIDIA (NCCL only) repos..."
for repo in fedora-nvidia fedora-multimedia; do
    curl -fsSL --retry 3 "https://negativo17.org/repos/$repo.repo" -o "/etc/yum.repos.d/$repo.repo"
done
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

# 2 — Versions
# =============================================================================
VERSION=$(gh_latest_release ggml-org/llama.cpp)
TAG="v$VERSION"
describe_git_tag "$URL.git" "$TAG"
ok "llama.cpp $TAG"

# NCCL: the newest build for negativo17's CUDA major, at or below its minor.
CUDA_VER=$(dnf repoquery -q --latest-limit=1 --arch x86_64 --repo fedora-nvidia \
    --qf '%{version}\n' cuda-cudart | head -1)
[[ $CUDA_VER =~ ^([0-9]+)\.([0-9]+) ]] || die "cannot read negativo17's CUDA version: '$CUDA_VER'"
CUDA_MAJOR=${BASH_REMATCH[1]} CUDA_MINOR=${BASH_REMATCH[2]}
NCCL_EVR=$(dnf repoquery -q --arch x86_64 --repo nvidia-cuda-rhel10 \
        --qf '%{version}-%{release}\n' libnccl-devel |
    awk -F'[+]cuda' -v major="$CUDA_MAJOR" -v minor="$CUDA_MINOR" '
        { split($2, v, "."); if (v[1] == major && v[2] + 0 <= minor) print }' |
    sort -V | tail -1)
[[ -n $NCCL_EVR ]] || die "NVIDIA has no libnccl for CUDA ${CUDA_MAJOR}.x up to ${CUDA_MAJOR}.${CUDA_MINOR}"
ok "CUDA $CUDA_VER, NCCL $NCCL_EVR"

# 3 — Build dependencies (-devel versions are recorded: a new CUDA, cuBLAS,
#     NCCL, Vulkan or OpenSSL rebuilds the package)
# =============================================================================
build_deps rpm-build gcc-c++ cmake ninja-build git-core cargo rust \
    openssl-devel \
    vulkan-headers vulkan-loader-devel glslc spirv-headers-devel \
    cuda-nvcc cuda-crt libnvvm-devel cuda-cudart-devel cuda-cudart-static libcublas-devel cccl-devel cuda-nvml-devel \
    nvidia-driver-cuda-libs cuda-gcc gcc15-c++ \
    "libnccl-devel = $NCCL_EVR"

describe_rpm llama-cpp "$VERSION" "$NVR_ARCH"
describe_rpm llama-cpp-devel "$VERSION" "$NVR_ARCH"
describe_rpm llama-cpp-nvidia "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)

# 4 — Source
# =============================================================================
info "Cloning $TAG (blobless: full history for the build number, no old blobs)..."
SRC="$WORKDIR/src"
git clone -q --filter=blob:none --branch "$TAG" "$URL.git" "$SRC" 2>&1 | grep -v 'is not a commit' || true
[[ -f $SRC/CMakeLists.txt ]] || die "clone of $TAG failed"
COMMIT=$(git -C "$SRC" rev-parse --short HEAD)
BUILD_NUMBER=$(git -C "$SRC" rev-list --count HEAD)
ok "Source at $COMMIT, build $BUILD_NUMBER"

# 5 — Configure
# =============================================================================
# Fedora's hardening flags, without what only serves Fedora's own debuginfo
# and annobin checks (-g, annobin), and without its -flto: LTO buys ggml
# nothing (its hot loops are within one file) and does not mix with the
# per-variant -march of the CPU backends. -O3 comes from the Release type.
HARDEN="-pipe -fexceptions -Wp,-U_FORTIFY_SOURCE,-D_FORTIFY_SOURCE=3 -fstack-protector-strong \
-fstack-clash-protection -fcf-protection -fasynchronous-unwind-tables -mtls-dialect=gnu2 \
-specs=/usr/lib/rpm/redhat/redhat-hardened-cc1"
export CFLAGS="$HARDEN"
export CXXFLAGS="$HARDEN -Wp,-D_GLIBCXX_ASSERTIONS"
export LDFLAGS="-Wl,-z,relro -Wl,-z,now -Wl,--as-needed -specs=/usr/lib/rpm/redhat/redhat-hardened-ld"
# nvcc's host compiler (g++-15) gets the same hardening, and -fPIE to match the
# PIE link above (CMake adds -fPIC after it for shared libraries).
CUDA_HOST_HARDEN="-Xcompiler=-fPIE,-fstack-protector-strong,-fstack-clash-protection,-fcf-protection"
export CARGO_HOME="$WORKDIR/cargo-home"

# CUDA: pre-compiled code for desktop GPUs (RTX 30, RTX 40, RTX 50 with
# native FP4), the same set upstream's releases build, plus PTX that H100,
# B200 and future GPUs JIT-compile on first load. RTX 20/GTX 16 and A100
# use the Vulkan backend: compiling for every generation took about 23.5
# CPU-hours, too close to a 4-core runner's 6-hour job limit.
CUDA_ARCHS="86-real;89-real;120a-real;90-virtual"

BUILD="$WORKDIR/build"
info "Configuring..."
cmake -S "$SRC" -B "$BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_INSTALL_LIBDIR=lib64 \
    -DCMAKE_SKIP_INSTALL_RPATH=ON \
    -DBUILD_SHARED_LIBS=ON \
    -DGGML_NATIVE=OFF \
    -DGGML_BACKEND_DL=ON \
    -DGGML_CPU_ALL_VARIANTS=ON \
    -DGGML_BACKEND_DIR=/usr/lib64/ggml \
    -DGGML_OPENMP=ON \
    -DGGML_CCACHE=OFF \
    -DGGML_LTO=OFF \
    -DGGML_VULKAN=ON \
    -DGGML_CUDA=ON \
    -DCMAKE_CUDA_COMPILER=/usr/bin/nvcc \
    -DCMAKE_CUDA_HOST_COMPILER=/usr/bin/g++-15 \
    -DCMAKE_CUDA_RUNTIME_LIBRARY=Shared \
    -DCMAKE_CUDA_FLAGS="$CUDA_HOST_HARDEN" \
    -DCMAKE_CUDA_ARCHITECTURES="$CUDA_ARCHS" \
    -DGGML_CUDA_FA_ALL_QUANTS=ON \
    -DGGML_CUDA_NCCL=ON \
    -DLLAMA_BUILD_IS_DEV=OFF \
    -DLLAMA_BUILD_TESTS=OFF \
    -DLLAMA_BUILD_EXAMPLES=OFF \
    -DLLAMA_BUILD_TOOLS=ON \
    -DLLAMA_BUILD_SERVER=ON \
    -DLLAMA_BUILD_APP=ON \
    -DLLAMA_TOOLS_INSTALL=ON \
    -DLLAMA_OPENSSL=ON \
    -DLLAMA_BUILD_UI=OFF \
    -DLLAMA_USE_PREBUILT_UI=ON \
    -DLLAMA_CONNECT=OFF \
    -DLLAMA_LLGUIDANCE=ON \
    2>&1 | tee "$WORKDIR/configure.log"
# ggml only warns when NCCL is missing; that build would quietly lack it.
! grep -q 'NCCL not found' "$WORKDIR/configure.log" || die "NCCL was not found"
grep -qF "Using CMAKE_CUDA_ARCHITECTURES=$CUDA_ARCHS " "$WORKDIR/configure.log" ||
    die "CUDA architectures were not taken as given"
ok "Configured"

# 6 — Build (CPU time is printed: it tells how long a 4-core CI runner takes)
# =============================================================================
info "Building..."
TIMEFORMAT='[•] build: %R s wall, %U s user, %S s system'
time cmake --build "$BUILD"
ok "Built"

STAGE="$WORKDIR/stage"
DESTDIR="$STAGE" cmake --install "$BUILD"
# Static helper libraries are linked into the tools already; test binaries
# are for ctest only.
rm -f "$STAGE"/usr/lib64/*.a "$STAGE"/usr/lib64/libggml_shared.* "$STAGE"/usr/bin/test-*

# 7 — Check what was built
# =============================================================================
LIB="$STAGE/usr/lib64"
CPU_VARIANTS=$(find "$LIB/ggml" -name 'libggml-cpu-*.so' | wc -l)
((CPU_VARIANTS >= 10)) || die "only $CPU_VARIANTS CPU backend variants"
for f in "$LIB/ggml/libggml-vulkan.so" "$LIB/ggml/libggml-cuda.so" "$STAGE/usr/bin/llama" \
         "$STAGE/usr/bin/llama-server" "$STAGE/usr/bin/llama-cli"; do
    [[ -f $f ]] || die "missing: ${f#"$STAGE"}"
done
NEEDED=$(readelf -d "$LIB/ggml/libggml-cuda.so" | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p')
for so in libnccl.so.2 libcublas.so.13 libcudart.so.13 libcuda.so.1; do
    grep -qx "$so" <<<"$NEEDED" || die "libggml-cuda.so does not link $so"
done
BUNDLED=$(find "$STAGE" -name 'libcu*.so*' -o -name 'libnccl*')
[[ -z $BUNDLED ]] || die "CUDA libraries were bundled: $BUNDLED"
ok "$CPU_VARIANTS CPU variants, Vulkan, CUDA (NCCL, cuBLAS) present"

# 8 — RPMs
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat >"$RPMBUILD/SPECS/llama-cpp.spec" <<SPEC
%global debug_package %{nil}

Name:           llama-cpp
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        LLM inference in C/C++
License:        MIT
URL:            ${URL}

%description
llama.cpp runs large language models locally: llama-server (an
OpenAI-compatible API with a web UI), llama-cli, llama-bench, the unified
llama tool and more. ggml's CPU backend is built for every x86 level from
SSE4.2 to AVX-512 and AMX and picks the best one at runtime; the Vulkan
backend runs on AMD, Intel and NVIDIA GPUs. Install llama-cpp-nvidia for CUDA.

%package devel
Summary:        Development files for llama.cpp and ggml
Requires:       %{name}%{?_isa} = %{version}-%{release}

%description devel
Headers, CMake and pkg-config files for libllama and ggml.

%package nvidia
Summary:        CUDA backend for llama.cpp
Requires:       %{name}%{?_isa} = %{version}-%{release}

%description nvidia
ggml's CUDA backend for llama.cpp: pre-compiled for RTX 30, 40 and 50, and
JIT-compiled on first load for H100, B200 and newer GPUs. Flash attention for
every KV cache type, and NCCL for splitting one model across GPUs. Older GPUs
(RTX 20, GTX 16) use the Vulkan backend.

%install
cp -a "$STAGE"/. %{buildroot}/
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/%{name}/LICENSE

%files
%license /usr/share/licenses/%{name}/LICENSE
/usr/bin/*
/usr/lib64/lib*.so.*
%dir /usr/lib64/ggml
/usr/lib64/ggml/libggml-cpu-*.so
/usr/lib64/ggml/libggml-vulkan.so

%files devel
/usr/include/*
/usr/lib64/lib*.so
/usr/lib64/cmake/*
/usr/lib64/pkgconfig/*

%files nvidia
/usr/lib64/ggml/libggml-cuda.so

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build from ${TAG}
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/llama-cpp.spec" 2>&1 | grep -v '^Wrote:' || true
for pkg in llama-cpp llama-cpp-devel llama-cpp-nvidia; do
    f=$(find "$RPMBUILD/RPMS" -name "$pkg-$VERSION-*.rpm" -print -quit)
    [[ -f $f ]] || die "$pkg RPM not built"
    cp "$f" /output/
done

# 9 — Smoke test: install them here and run the tools
# =============================================================================
info "Installing the built RPMs to test them..."
dnf install -y -q --setopt=install_weak_deps=False /output/llama-cpp-*.rpm
llama --version
llama-cli --list-devices
LDD=$(ldd /usr/lib64/ggml/libggml-cuda.so)
[[ $LDD != *'not found'* ]] || die "libggml-cuda.so has unresolved libraries: $LDD"
for f in /output/*.rpm; do
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}  %{SIZE}\n' "$f"
done
ok "llama-cpp RPMs ready"
