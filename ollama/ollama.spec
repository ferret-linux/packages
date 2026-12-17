# ================================================================
#  ollama.spec — RPM spec for ollama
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
# The runner finds its libraries through $ORIGIN, as upstream ships it.
%global __brp_check_rpaths %{nil}
# Private libraries: nothing else may link against them.
%global __provides_exclude_from ^/usr/lib/ollama/.*$
%global __requires_exclude ^lib(ggml|llama|mtmd).*\\.so.*$

Name:           ollama
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Run large language models locally
License:        MIT
URL:            %{upstream_url}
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
cp -a "%{stage_dir}"/. %{buildroot}/
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/%{name}/LICENSE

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
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build from %{upstream_tag}
