#!/bin/bash
# =============================================================================
#  whisper-cpp/build.sh — whisper.cpp, latest release, every backend
#
#    whisper-cpp         whisper-cli, whisper-server, whisper-stream (live
#                        microphone), whisper-command,
#                        whisper-bench, whisper-quantize, VAD, parakeet-cli,
#                        parakeet-quantize, whisper-download-model; ggml's
#                        CPU (every x86 level) and Vulkan backends
#    whisper-cpp-nvidia  the CUDA backend
#
#  Its ggml is private, in /usr/lib64/whisper-cpp: it is the exact ggml this
#  whisper.cpp release was made and tested with, so a llama.cpp release (which
#  owns the system ggml) can never break it. Hence no -devel package.
#
#  CUDA comes from negativo17, as in Mink's images; nvcc 13 needs GCC 15 as
#  its host compiler (Fedora's is 16): cuda-gcc pulls in gcc15-c++. ffmpeg
#  (more input formats) comes from negativo17's multimedia repo, as in Mink.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

URL=https://github.com/ggml-org/whisper.cpp
WORKDIR=$(mktemp -d /tmp/whisper-cpp.XXXXXX)
PRIV=/usr/lib64/whisper-cpp

# 1 — Repos (build-time only)
# =============================================================================
info "Adding negativo17 repos..."
for repo in fedora-nvidia fedora-multimedia; do
    curl -fsSL --retry 3 "https://negativo17.org/repos/$repo.repo" -o "/etc/yum.repos.d/$repo.repo"
done
dnf -y -q makecache
ok "Repos ready"

# 2 — Source
# =============================================================================
VERSION=$(gh_latest_release ggml-org/whisper.cpp)
TAG="v$VERSION"
fetch_tarball "$URL/archive/refs/tags/$TAG.tar.gz" "$WORKDIR/src.tar.gz"
ok "whisper.cpp $TAG"

# 3 — Build dependencies (-devel versions are recorded: a new CUDA, cuBLAS,
#     Vulkan, SDL, curl or ffmpeg rebuilds the package)
# =============================================================================
build_deps rpm-build gcc-c++ cmake ninja-build \
    libcurl-devel sdl2-compat-devel ffmpeg-devel \
    vulkan-headers vulkan-loader-devel glslc spirv-headers-devel \
    cuda-nvcc cuda-crt libnvvm-devel cuda-cudart-devel cuda-cudart-static libcublas-devel cccl-devel cuda-nvml-devel \
    nvidia-driver-cuda-libs cuda-gcc gcc15-c++

describe_rpm whisper-cpp "$VERSION" "$NVR_ARCH"
describe_rpm whisper-cpp-nvidia "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)

tar -xf "$WORKDIR/src.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/whisper.cpp-$VERSION"
[[ -f $SRC/CMakeLists.txt ]] || die "Unexpected archive layout"

# No whisper-talk-llama: it downloads llama.cpp with git while configuring, or
# links the system llama.cpp, whose ggml would clash with whisper's own.
grep -qx '        add_subdirectory(talk-llama)' "$SRC/examples/CMakeLists.txt" ||
    die "examples/CMakeLists.txt no longer adds talk-llama as expected"
sed -i '/^        add_subdirectory(talk-llama)$/d' "$SRC/examples/CMakeLists.txt"

# 4 — Configure
# =============================================================================
# Fedora's hardening flags, without -g, annobin and -flto (see llama-cpp).
HARDEN="-pipe -fexceptions -Wp,-U_FORTIFY_SOURCE,-D_FORTIFY_SOURCE=3 -fstack-protector-strong \
-fstack-clash-protection -fcf-protection -fasynchronous-unwind-tables -mtls-dialect=gnu2 \
-specs=/usr/lib/rpm/redhat/redhat-hardened-cc1"
export CFLAGS="$HARDEN"
export CXXFLAGS="$HARDEN -Wp,-D_GLIBCXX_ASSERTIONS"
export LDFLAGS="-Wl,-z,relro -Wl,-z,now -Wl,--as-needed -specs=/usr/lib/rpm/redhat/redhat-hardened-ld"
# nvcc's host compiler (g++-15) gets the same hardening, and -fPIE to match the
# PIE link above (CMake adds -fPIC after it for shared libraries).
CUDA_HOST_HARDEN="-Xcompiler=-fPIE,-fstack-protector-strong,-fstack-clash-protection,-fcf-protection"

# The same GPU targets as llama-cpp (see there). No GGML_CUDA_FA_ALL_QUANTS: whisper does not use quantized KV caches.
# No NCCL: whisper runs on one GPU.
CUDA_ARCHS="86-real;89-real;120a-real;90-virtual"

BUILD="$WORKDIR/build"
info "Configuring..."
cmake -S "$SRC" -B "$BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_INSTALL_LIBDIR=lib64/whisper-cpp \
    -DCMAKE_INSTALL_RPATH="$PRIV" \
    -DBUILD_SHARED_LIBS=ON \
    -DGGML_NATIVE=OFF \
    -DGGML_BACKEND_DL=ON \
    -DGGML_CPU_ALL_VARIANTS=ON \
    -DGGML_BACKEND_DIR="$PRIV/ggml" \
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
    -DGGML_CUDA_NCCL=OFF \
    -DWHISPER_BUILD_IS_DEV=OFF \
    -DWHISPER_BUILD_TESTS=OFF \
    -DWHISPER_BUILD_EXAMPLES=ON \
    -DWHISPER_BUILD_SERVER=ON \
    -DWHISPER_SDL2=ON \
    -DWHISPER_CURL=ON \
    -DWHISPER_COMMON_FFMPEG=ON \
    2>&1 | tee "$WORKDIR/configure.log"
grep -qF "Using CMAKE_CUDA_ARCHITECTURES=$CUDA_ARCHS " "$WORKDIR/configure.log" ||
    die "CUDA architectures were not taken as given"
ok "Configured"

# 5 — Build (CPU time is printed: it tells how long a 4-core CI runner takes)
# =============================================================================
info "Building..."
TIMEFORMAT='[•] build: %R s wall, %U s user, %S s system'
time cmake --build "$BUILD"
ok "Built"

STAGE="$WORKDIR/stage"
DESTDIR="$STAGE" cmake --install "$BUILD"
# Private ggml: no headers, CMake or pkg-config files that would clash with
# llama-cpp-devel's, no static libraries, no unversioned links.
rm -rf "${STAGE:?}"/usr/include "${STAGE:?}$PRIV"/cmake "${STAGE:?}$PRIV"/pkgconfig
find "$STAGE$PRIV" -maxdepth 1 \( -name '*.a' -o -name '*.so' \) -delete

# Model downloader: upstream's script saves beside itself by default, which
# is read-only /usr here, so the wrapper defaults to the user's data dir.
install -Dm755 "$SRC/models/download-ggml-model.sh" "$STAGE/usr/share/whisper-cpp/download-ggml-model.sh"
cat >"$STAGE/usr/bin/whisper-download-model" <<'EOF'
#!/bin/sh
# whisper-download-model <model> [dir]: fetch a whisper.cpp ggml model,
# by default into ~/.local/share/whisper-cpp/models.
dir=${2:-${XDG_DATA_HOME:-$HOME/.local/share}/whisper-cpp/models}
mkdir -p "$dir" || exit
exec /usr/share/whisper-cpp/download-ggml-model.sh "$1" "$dir"
EOF
chmod 755 "$STAGE/usr/bin/whisper-download-model"

# 6 — Check what was built
# =============================================================================
CPU_VARIANTS=$(find "$STAGE$PRIV/ggml" -name 'libggml-cpu-*.so' | wc -l)
((CPU_VARIANTS >= 10)) || die "only $CPU_VARIANTS CPU backend variants"
for f in "$PRIV/ggml/libggml-vulkan.so" "$PRIV/ggml/libggml-cuda.so" /usr/bin/whisper-cli \
         /usr/bin/whisper-server /usr/bin/whisper-stream /usr/bin/parakeet-cli; do
    [[ -f $STAGE$f ]] || die "missing: $f"
done
BUNDLED=$(find "$STAGE" -name 'libcu*.so*')
[[ -z $BUNDLED ]] || die "CUDA libraries were bundled: $BUNDLED"
ok "$CPU_VARIANTS CPU variants, Vulkan, CUDA present"
ls "$STAGE/usr/bin"

# 7 — RPMs
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat >"$RPMBUILD/SPECS/whisper-cpp.spec" <<SPEC
%global debug_package %{nil}
# The private libraries are not for other packages to link against.
%global __provides_exclude_from ^${PRIV}/.*$
%global __requires_exclude ^lib(whisper|parakeet|ggml.*)\\\\.so.*$

Name:           whisper-cpp
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Speech recognition with OpenAI's Whisper and NVIDIA's Parakeet
License:        MIT
URL:            ${URL}

%description
whisper.cpp transcribes speech locally: whisper-cli for files (with subtitle
output), whisper-server (an HTTP transcription API), whisper-stream for live
captions from the microphone, whisper-command, parakeet-cli, and tools to
benchmark and quantize models. whisper-download-model fetches models. ggml's
CPU backend is built for every x86 level and picks the best at runtime; the
Vulkan backend runs on AMD, Intel and NVIDIA GPUs. Install whisper-cpp-nvidia
for CUDA.

%package nvidia
Summary:        CUDA backend for whisper.cpp
Requires:       %{name}%{?_isa} = %{version}-%{release}

%description nvidia
ggml's CUDA backend for whisper.cpp: pre-compiled for RTX 30, 40 and 50, and
JIT-compiled on first load for H100, B200 and newer GPUs. Older GPUs (RTX 20,
GTX 16) use the Vulkan backend.

%install
cp -a "$STAGE"/. %{buildroot}/
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/%{name}/LICENSE

%files
%license /usr/share/licenses/%{name}/LICENSE
/usr/bin/*
/usr/share/whisper-cpp
%dir ${PRIV}
${PRIV}/lib*.so.*
%dir ${PRIV}/ggml
${PRIV}/ggml/libggml-cpu-*.so
${PRIV}/ggml/libggml-vulkan.so

%files nvidia
${PRIV}/ggml/libggml-cuda.so

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build from ${TAG}
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/whisper-cpp.spec" 2>&1 | grep -v '^Wrote:' || true
for pkg in whisper-cpp whisper-cpp-nvidia; do
    f=$(find "$RPMBUILD/RPMS" -name "$pkg-$VERSION-*.rpm" -print -quit)
    [[ -f $f ]] || die "$pkg RPM not built"
    cp "$f" /output/
done

# 8 — Smoke test: install them here and run the tools
# =============================================================================
info "Installing the built RPMs to test them..."
dnf install -y -q --setopt=install_weak_deps=False /output/whisper-cpp-*.rpm
whisper-cli --help >/dev/null
LDD=$(ldd /usr/bin/whisper-cli "$PRIV/ggml/libggml-cuda.so")
[[ $LDD != *'not found'* ]] || die "unresolved libraries: $LDD"
for f in /output/*.rpm; do
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}  %{SIZE}\n' "$f"
done
ok "whisper-cpp RPMs ready"
