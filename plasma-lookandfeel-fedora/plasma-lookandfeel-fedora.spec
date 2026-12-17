# ================================================================
#  plasma-lookandfeel-fedora.spec — RPM spec for plasma-lookandfeel-fedora
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

Name:           plasma-lookandfeel-fedora
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Empty replacement for plasma-lookandfeel-fedora
License:        MPL-2
BuildArch:      noarch

Provides:       plasma-lookandfeel-fedora = %{version}-%{release}

Obsoletes:      plasma-lookandfeel-fedora < %{version}

%description
Empty drop-in replacement for plasma-lookandfeel-fedora.
Satisfies all dependencies without installing any Fedora Plasma theming.

%install
# intentionally empty

%files
# intentionally empty

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Empty replacement for plasma-lookandfeel-fedora (no Fedora theming)
