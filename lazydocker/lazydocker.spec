# ================================================================
#  lazydocker.spec — RPM spec for lazydocker
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream}          $UPSTREAM
# ================================================================

Name:           lazydocker
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Simple terminal UI for Docker and docker-compose
License:        MIT
URL:            https://github.com/%{upstream}
Source0:        lazydocker
BuildArch:      x86_64

%description
lazydocker is a simple terminal UI for both docker and docker-compose,
written in Go with the gocui library.

%install
mkdir -p %{buildroot}%{_bindir}
install -m 0755 %{SOURCE0} %{buildroot}%{_bindir}/lazydocker

%files
%{_bindir}/lazydocker

%changelog
* %(date "+%a %b %d %Y") Reynard Linux <reynard-linux> - %{version}-1
- Package upstream %{pkg_version} Linux x86_64 release binary
