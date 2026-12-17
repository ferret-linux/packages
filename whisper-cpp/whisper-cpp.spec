# ================================================================
#  whisper-cpp.spec — RPM spec for whisper-cpp
#  Rendered by build.sh with spec_from, which defines:
#    %{priv}              $PRIV
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{stage_dir}         $STAGE
#    %{src_dir}           $SRC
#    %{changelog_date}    $CHANGELOG_DATE
#    %{upstream_tag}      $TAG
# ================================================================

%global debug_package %{nil}
# The private libraries are not for other packages to link against.
%global __provides_exclude_from ^%{priv}/.*$
%global __requires_exclude ^lib(whisper|parakeet|ggml.*)\\.so.*$

Name:           whisper-cpp
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Speech recognition with OpenAI's Whisper and NVIDIA's Parakeet
License:        MIT
URL:            %{upstream_url}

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
cp -a "%{stage_dir}"/. %{buildroot}/
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/%{name}/LICENSE

%files
%license /usr/share/licenses/%{name}/LICENSE
/usr/bin/*
/usr/share/whisper-cpp
%dir %{priv}
%{priv}/lib*.so.*
%dir %{priv}/ggml
%{priv}/ggml/libggml-cpu-*.so
%{priv}/ggml/libggml-vulkan.so

%files nvidia
%{priv}/ggml/libggml-cuda.so

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build from %{upstream_tag}
