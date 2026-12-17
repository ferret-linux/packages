# ================================================================
#  llama-cpp.spec — RPM spec for llama-cpp
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{stage_dir}         $STAGE
#    %{src_dir}           $SRC
#    %{changelog_date}    $CHANGELOG_DATE
#    %{upstream_tag}      $TAG
# ================================================================

%global debug_package %{nil}

Name:           llama-cpp
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        LLM inference in C/C++
License:        MIT
URL:            %{upstream_url}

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
cp -a "%{stage_dir}"/. %{buildroot}/
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/%{name}/LICENSE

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
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build from %{upstream_tag}
