# ================================================================
#  asdcontrol.spec — RPM spec for asdcontrol
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{src_dir}           $SRC
#    %{recipe_dir}        this folder
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}

Name:           asdcontrol
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Brightness control for Apple Studio Display and Pro Display XDR
License:        GPL-2.0-or-later
URL:            %{upstream_url}
BuildRequires:  gcc-c++
BuildRequires:  systemd-rpm-macros

%description
asdcontrol reads and sets the brightness of the Apple Studio Display and the
Pro Display XDR over USB. The user at the machine needs no root to use it.

%build
%set_build_flags
$CXX $CXXFLAGS $LDFLAGS "%{src_dir}/asdcontrol.cpp" -o asdcontrol

%install
install -Dm755 asdcontrol %{buildroot}%{_bindir}/asdcontrol
install -Dm644 "%{recipe_dir}/70-asdcontrol.rules" %{buildroot}%{_udevrulesdir}/70-asdcontrol.rules
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}%{_licensedir}/asdcontrol/LICENSE
install -Dm644 "%{src_dir}/README.md" %{buildroot}%{_docdir}/asdcontrol/README.md

%files
%{_bindir}/asdcontrol
%{_udevrulesdir}/70-asdcontrol.rules
%license %{_licensedir}/asdcontrol/LICENSE
%doc %{_docdir}/asdcontrol/README.md

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
