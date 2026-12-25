# ================================================================
#  kitty.spec — RPM spec for kitty
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{stage_dir}         $STAGE
#    %{src_dir}           $SRC
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}

Name:           kitty
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        A fast GPU terminal with tabs, splits and images
License:        GPL-3.0-only AND LGPL-2.1-or-later AND Zlib AND MIT AND BSD-2-Clause AND CC0-1.0
URL:            %{upstream_url}
Requires:       python3
Requires:       hicolor-icon-theme
# The parts Fedora packages apart are all in this one.
%global whole %{version}-%{release}
Provides:       kitty-kitten = %{whole}
Obsoletes:      kitty-kitten < %{whole}
Provides:       kitty-terminfo = %{whole}
Obsoletes:      kitty-terminfo < %{whole}
Provides:       kitty-shell-integration = %{whole}
Obsoletes:      kitty-shell-integration < %{whole}

%description
kitty is a terminal drawn by the GPU, with tabs, splits, images, and small
programs called kittens that extend it.

%install
mkdir -p %{buildroot}/usr
cp -a "%{stage_dir}/." %{buildroot}/usr/
rm -rf %{buildroot}/usr/share/doc/kitty
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/kitty/LICENSE

%files
/usr/bin/kitty
/usr/bin/kitten
/usr/lib64/kitty
/usr/share/applications/*.desktop
/usr/share/icons/hicolor/*/apps/kitty.*
/usr/share/man/man1/kitt*.1*
/usr/share/man/man5/kitty.conf.5*
/usr/share/terminfo/x/xterm-kitty
%license /usr/share/licenses/kitty/LICENSE

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
