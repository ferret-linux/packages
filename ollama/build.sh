#!/bin/bash
# =============================================================================
#  ollama/build.sh — Ollama, latest release, built the way upstream builds it
#
#    ollama         /usr/bin/ollama, its llama.cpp runner (llama-server) with
#                   ggml's CPU (every x86 level, picked at runtime) and Vulkan
#                   backends in /usr/lib/ollama, and a hardened system service
#                   keeping models in /var/lib/ollama
#    ollama-nvidia  the CUDA backend (/usr/lib/ollama/cuda_v13)
#
#  The runner is upstream's own: llama/server built once per backend from
#  its CMake presets, against the llama.cpp commit Ollama pins
#  (LLAMA_CPP_VERSION) with Ollama's compat patch, which its CMake applies.
#  The only change is the CUDA architecture list: real code for every
#  generation instead of upstream's PTX-only list, so nothing is
#  JIT-compiled on first load. Ollama's bundled copies of cuBLAS and cudart
#  are dropped for negativo17's, which Mink's NVIDIA images carry.
#
#  Not built: the MLX engine (it needs MLX built with CUDA and NCCL; too
#  niche for its build cost) and ROCm (Vulkan covers AMD).
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
# shellcheck source=../.github/scripts/lib.sh
source "${FERRET_LIB:?}"

URL=https://github.com/ollama/ollama
WORKDIR=$(mktemp -d /tmp/ollama.XXXXXX)

# 1 — Repos (build-time only)
# =============================================================================
info "Adding negativo17 repos..."
for repo in fedora-nvidia fedora-multimedia; do
    curl -fsSL --retry 3 "https://negativo17.org/repos/$repo.repo" -o "/etc/yum.repos.d/$repo.repo"
done
dnf -y -q makecache
ok "Repos ready"

# 2 — Sources: Ollama, and the llama.cpp commit it pins
# =============================================================================
VERSION=$(gh_latest_release ollama/ollama)
TAG="v$VERSION"
fetch_tarball "$URL/archive/refs/tags/$TAG.tar.gz" "$WORKDIR/ollama.tar.gz"
LLAMA_CPP=$(tar -xzOf "$WORKDIR/ollama.tar.gz" --wildcards '*/LLAMA_CPP_VERSION' | tr -d '[:space:]')
[[ $LLAMA_CPP =~ ^[A-Za-z0-9._-]+$ ]] || die "cannot read LLAMA_CPP_VERSION: '$LLAMA_CPP'"
fetch_tarball "https://github.com/ggml-org/llama.cpp/archive/$LLAMA_CPP.tar.gz" "$WORKDIR/llama.cpp.tar.gz"
ok "ollama $TAG, llama.cpp $LLAMA_CPP"

# 3 — Build dependencies (-devel versions are recorded: a new CUDA, cuBLAS
#     or Vulkan rebuilds the package)
# =============================================================================
build_deps rpm-build gcc-c++ cmake ninja-build ccache git-core golang systemd-rpm-macros \
    vulkan-headers vulkan-loader-devel glslc spirv-headers-devel \
    cuda-nvcc cuda-crt libnvvm-devel cuda-cudart-devel cuda-cudart-static libcublas-devel cccl-devel cuda-nvml-devel \
    nvidia-driver-cuda-libs cuda-gcc gcc15-c++

describe_rpm ollama "$VERSION" "$NVR_ARCH"
describe_rpm ollama-nvidia "$VERSION" "$NVR_ARCH"
describe_done
RELEASE=$(mink_release)

tar -xzf "$WORKDIR/ollama.tar.gz" -C "$WORKDIR"
SRC="$WORKDIR/ollama-$VERSION"
[[ -f $SRC/go.mod && -d $SRC/llama/server ]] || die "Unexpected archive layout"
LLAMA_SRC="$WORKDIR/llama.cpp"
mkdir -p "$LLAMA_SRC"
tar -xzf "$WORKDIR/llama.cpp.tar.gz" -C "$LLAMA_SRC" --strip-components=1

# 4 — Runner: llama-server per backend, upstream's presets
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
# The three passes compile the same llama.cpp; ccache compiles it once.
export CCACHE_DIR="$WORKDIR/ccache" CCACHE_MAXSIZE=20G

# The same GPU targets as llama-cpp (see there). Ollama only allows f16, q8_0 and q4_0 KV caches, which the default
# flash-attention kernels cover, and splits models across GPUs by layer, so
# no FA_ALL_QUANTS and no NCCL (upstream builds without it too).
CUDA_ARCHS="86-real;89-real;120a-real;90-virtual"

STAGE="$WORKDIR/stage"
TIMEFORMAT='[•] %R s wall, %U s user, %S s system'
runner() {
    local preset=$1 dir=$2
    shift 2
    info "Runner: $preset"
    cmake -S "$SRC/llama/server" --preset "$preset" \
        -DFETCHCONTENT_SOURCE_DIR_LLAMA_CPP="$LLAMA_SRC" "$@" 2>&1 | tee "$WORKDIR/$preset.log"
    time cmake --build "$SRC/build/$dir"
    cmake --install "$SRC/build/$dir" --component llama-server --prefix "$STAGE/usr"
}
cd "$SRC"
runner cpu llama-server-cpu
runner vulkan llama-server-vulkan
runner llama_cuda_v13_user_arch llama-server-cuda_v13 \
    -DCMAKE_CUDA_COMPILER=/usr/bin/nvcc \
    -DCMAKE_CUDA_HOST_COMPILER=/usr/bin/g++-15 \
    -DCMAKE_CUDA_RUNTIME_LIBRARY=Shared \
    -DCMAKE_CUDA_FLAGS="-t 4 $CUDA_HOST_HARDEN" \
    -DCMAKE_CUDA_ARCHITECTURES="$CUDA_ARCHS" \
    -DGGML_CUDA_NCCL=OFF
grep -qF "Using CMAKE_CUDA_ARCHITECTURES=$CUDA_ARCHS " "$WORKDIR/llama_cuda_v13_user_arch.log" ||
    die "CUDA architectures were not taken as given"
ccache -s | sed -n '1,6p' || true

LIB="$STAGE/usr/lib/ollama"
# negativo17's CUDA libraries, not Ollama's bundled copies.
rm -f "$LIB"/cuda_v13/libcublas* "$LIB"/cuda_v13/libcudart*

# 5 — The ollama binary
# =============================================================================
info "Building ollama..."
export GOTOOLCHAIN=auto GOPATH="$WORKDIR/go" GOMODCACHE="$WORKDIR/go/mod" GOCACHE="$WORKDIR/go/cache"
export CGO_ENABLED=1 CGO_CFLAGS="-O2 $HARDEN" CGO_CXXFLAGS="-O2 $HARDEN" CGO_LDFLAGS="$LDFLAGS"
GO_LDFLAGS="-s -w -linkmode=external -X=github.com/ollama/ollama/version.Version=$VERSION"
GO_LDFLAGS+=" -X=github.com/ollama/ollama/server.mode=release"
time go build -trimpath -buildmode=pie -ldflags="$GO_LDFLAGS" -o "$STAGE/usr/bin/ollama" .
OLLAMA_VERSION=$("$STAGE/usr/bin/ollama" --version 2>&1)
[[ $OLLAMA_VERSION == *"$VERSION"* ]] || die "ollama reports '$OLLAMA_VERSION', not $VERSION"
ok "ollama built"

# 6 — Check what was built
# =============================================================================
CPU_VARIANTS=$(find "$LIB" -maxdepth 1 -name 'libggml-cpu-*.so' | wc -l)
((CPU_VARIANTS >= 10)) || die "only $CPU_VARIANTS CPU backend variants"
for f in llama-server vulkan/libggml-vulkan.so cuda_v13/libggml-cuda.so; do
    [[ -f $LIB/$f ]] || die "missing: /usr/lib/ollama/$f"
done
NEEDED=$(readelf -d "$LIB/cuda_v13/libggml-cuda.so" | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p')
for so in libcublas.so.13 libcudart.so.13 libcuda.so.1; do
    grep -qx "$so" <<<"$NEEDED" || die "libggml-cuda.so does not link $so"
done
ok "$CPU_VARIANTS CPU variants, Vulkan, CUDA present"
find "$LIB" -maxdepth 2 | sort

# 7 — Service: models in /var/lib/ollama (/usr is read-only on bootc)
# =============================================================================
mkdir -p "$STAGE/usr/lib/systemd/system" "$STAGE/usr/lib/sysusers.d"
echo 'u ollama - "Ollama" /var/lib/ollama /usr/sbin/nologin' >"$STAGE/usr/lib/sysusers.d/ollama.conf"
cat >"$STAGE/usr/lib/systemd/system/ollama.service" <<'EOF'
[Unit]
Description=Ollama
Documentation=https://docs.ollama.com
After=network-online.target
Wants=network-online.target

[Service]
User=ollama
Group=ollama
# GPU access: /dev/dri for Vulkan.
SupplementaryGroups=render video
# Localhost only. To serve the network, override it with
#   systemctl edit ollama   ->   Environment=OLLAMA_HOST=0.0.0.0:11434
Environment=OLLAMA_HOST=127.0.0.1:11434
Environment=OLLAMA_MODELS=/var/lib/ollama/models
# Integrated GPUs too.
Environment=OLLAMA_IGPU_ENABLE=1
# Flash attention, and a q8_0 KV cache: about half the context memory of
# f16 at near-identical quality (ollama keeps f16 where flash attention is
# unsupported). For f16:   Environment=OLLAMA_KV_CACHE_TYPE=f16
Environment=OLLAMA_FLASH_ATTENTION=1
Environment=OLLAMA_KV_CACHE_TYPE=q8_0
ExecStart=/usr/bin/ollama serve
Restart=always
RestartSec=3
StateDirectory=ollama ollama/models
StateDirectoryMode=0750
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=read-only
ProtectControlGroups=yes
ProtectKernelModules=yes
RestrictSUIDSGID=yes
LockPersonality=yes

[Install]
WantedBy=multi-user.target
EOF

# 8 — RPMs
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat >"$RPMBUILD/SPECS/ollama.spec" <<SPEC
%global debug_package %{nil}
# The runner finds its libraries through \$ORIGIN, as upstream ships it.
%global __brp_check_rpaths %{nil}
# Private libraries: nothing else may link against them.
%global __provides_exclude_from ^/usr/lib/ollama/.*$
%global __requires_exclude ^lib(ggml|llama|mtmd).*\\\\.so.*$

Name:           ollama
Version:        ${VERSION}
Release:        ${RELEASE}%{?dist}
Summary:        Run large language models locally
License:        MIT
URL:            ${URL}
%{?sysusers_requires_compat}
# Fedora splits Ollama into ollama, ollama-base and per-GPU packages.
Provides:       ollama-base = %{version}-%{release}
Obsoletes:      ollama-base < %{version}-%{release}
Provides:       ollama-vulkan = %{version}-%{release}
Obsoletes:      ollama-vulkan < %{version}-%{release}
Obsoletes:      ollama-rocm < %{version}-%{release}

%description
Ollama runs large language models locally and serves them over an API.
ggml's CPU backend is built for every x86 level from SSE4.2 to AVX-512 and
AMX and picks the best at runtime; the Vulkan backend runs on AMD, Intel and
NVIDIA GPUs. The ollama service keeps models in /var/lib/ollama and listens on
127.0.0.1:11434. Install ollama-nvidia for CUDA.

%package nvidia
Summary:        CUDA backend for Ollama
Requires:       %{name}%{?_isa} = %{version}-%{release}

%description nvidia
Ollama's CUDA backend: pre-compiled for RTX 30, 40 and 50, and JIT-compiled
on first load for H100, B200 and newer GPUs. Older GPUs (RTX 20, GTX 16) use
the Vulkan backend.

%install
cp -a "$STAGE"/. %{buildroot}/
install -Dm644 "$SRC/LICENSE" %{buildroot}/usr/share/licenses/%{name}/LICENSE

%pre
%sysusers_create_compat %{buildroot}/usr/lib/sysusers.d/ollama.conf

%post
%systemd_post ollama.service

%preun
%systemd_preun ollama.service

%postun
%systemd_postun_with_restart ollama.service

%files
%license /usr/share/licenses/%{name}/LICENSE
/usr/bin/ollama
%dir /usr/lib/ollama
/usr/lib/ollama/llama-*
/usr/lib/ollama/lib*.so*
/usr/lib/ollama/*LICENSE*
/usr/lib/ollama/vulkan
/usr/lib/systemd/system/ollama.service
/usr/lib/sysusers.d/ollama.conf

%files nvidia
/usr/lib/ollama/cuda_v13

%changelog
* ${CHANGELOG_DATE} packages <actions@github.com> - ${VERSION}-${RELEASE}
- Automated build from ${TAG}
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/ollama.spec" 2>&1 | grep -v '^Wrote:' || true
for pkg in ollama ollama-nvidia; do
    f=$(find "$RPMBUILD/RPMS" -name "$pkg-$VERSION-*.rpm" -print -quit)
    [[ -f $f ]] || die "$pkg RPM not built"
    cp "$f" /output/
done

# 9 — Smoke test: install them here, start the server, list the devices
# =============================================================================
info "Installing the built RPMs to test them..."
dnf install -y -q --setopt=install_weak_deps=False /output/ollama-*.rpm
# Resolved the way ollama runs its runner: LD_LIBRARY_PATH holds
# llama-server's own directory (libggml-base) and the GPU one
# (llamaServerLibraryPaths in llm/llama_server.go). A bare ldd misses both.
LDD=$(LD_LIBRARY_PATH=/usr/lib/ollama:/usr/lib/ollama/cuda_v13 ldd /usr/lib/ollama/cuda_v13/libggml-cuda.so)
[[ $LDD != *'not found'* ]] || die "libggml-cuda.so has unresolved libraries: $LDD"
OLLAMA_MODELS="$WORKDIR/models" ollama serve >"$WORKDIR/serve.log" 2>&1 &
SERVE=$!
for _ in $(seq 30); do curl -fs http://127.0.0.1:11434/api/version && break; sleep 1; done
echo
kill "$SERVE" 2>/dev/null || true
wait "$SERVE" 2>/dev/null || true
grep -qi 'inference compute' "$WORKDIR/serve.log" || { cat "$WORKDIR/serve.log"; die "ollama serve did not start"; }
grep -i 'inference compute' "$WORKDIR/serve.log"
for f in /output/*.rpm; do
    rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}  %{SIZE}\n' "$f"
done
ok "ollama RPMs ready"
