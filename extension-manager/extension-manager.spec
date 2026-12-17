# ================================================================
#  extension-manager.spec — RPM spec for extension-manager
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{stage_dir}         $STAGING
#    %{files_list}        $FILES_LIST
#    %{changelog_date}    $CHANGELOG_DATE
#    %{upstream_tag}      $TAG
# ================================================================

Name:           extension-manager
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        A native tool for browsing and installing GNOME Shell Extensions
License:        GPL-3.0-only
BuildArch:      x86_64
URL:            https://github.com/mjakeman/extension-manager

Requires:       gtk4
Requires:       libadwaita
Requires:       json-glib
Requires:       libsoup3
Requires:       libxml2

%description
A native tool for browsing, installing, and managing GNOME Shell Extensions.
Written with GTK 4 and libadwaita.

%install
cp -a "%{stage_dir}/." "%{buildroot}/"

%files -f %{files_list}

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build from tag %{upstream_tag}
