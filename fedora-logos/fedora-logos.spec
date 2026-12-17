# ================================================================
#  fedora-logos.spec — RPM spec for fedora-logos
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

Name:           fedora-logos
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Empty replacement for fedora-logos
License:        MPL-2
BuildArch:      noarch

# Mirror every Provides from the real package so all dependents are satisfied
Provides:       fedora-logos = %{version}-%{release}
Provides:       gnome-logos = %{version}-%{release}
Provides:       redhat-logos = %{version}-%{release}
Provides:       system-logos = %{version}-%{release}
Provides:       config(fedora-logos) = %{version}-%{release}

# Replace the real package
Obsoletes:      fedora-logos < %{version}

%description
Empty drop-in replacement for fedora-logos.
Satisfies all dependencies without installing any Fedora branding files.

%install
# intentionally empty

%files
# intentionally empty

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Empty replacement for fedora-logos (no branding)
