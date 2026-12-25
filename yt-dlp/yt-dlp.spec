# ================================================================
#  yt-dlp.spec — RPM spec for yt-dlp
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{src_dir}           $SRC
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

# Upstream's file is a zip with a Python launch line in front: leave it whole.
%global __brp_mangle_shebangs %{nil}

Name:           yt-dlp
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Download video and audio from websites
License:        Unlicense AND ISC AND MIT
URL:            %{upstream_url}
BuildArch:      noarch
Requires:       python3
# What upstream calls its default dependencies.
Requires:       python3dist(brotli)
Requires:       python3dist(certifi)
Requires:       python3dist(mutagen)
Requires:       python3dist(pycryptodomex)
Requires:       python3dist(requests)
Requires:       python3dist(urllib3)
Requires:       python3dist(websockets)
# Fedora splits those out into a package of their own.
Provides:       yt-dlp+default = %{version}-%{release}
Obsoletes:      yt-dlp+default < %{version}-%{release}

%description
yt-dlp downloads video and audio from YouTube and many other sites, picks
formats, and saves subtitles and metadata alongside.

%install
install -Dm755 "%{src_dir}/yt-dlp" %{buildroot}/usr/bin/yt-dlp
install -Dm644 "%{src_dir}/yt-dlp.1" %{buildroot}/usr/share/man/man1/yt-dlp.1
install -Dm644 "%{src_dir}/completions/bash/yt-dlp" %{buildroot}/usr/share/bash-completion/completions/yt-dlp
install -Dm644 "%{src_dir}/completions/zsh/_yt-dlp" %{buildroot}/usr/share/zsh/site-functions/_yt-dlp
install -Dm644 "%{src_dir}/completions/fish/yt-dlp.fish" %{buildroot}/usr/share/fish/vendor_completions.d/yt-dlp.fish
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/yt-dlp/LICENSE

%files
/usr/bin/yt-dlp
/usr/share/man/man1/yt-dlp.1*
/usr/share/bash-completion/completions/yt-dlp
/usr/share/zsh/site-functions/_yt-dlp
/usr/share/fish/vendor_completions.d/yt-dlp.fish
%license /usr/share/licenses/yt-dlp/LICENSE

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
