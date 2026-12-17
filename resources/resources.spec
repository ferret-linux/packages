# ================================================================
#  resources.spec — RPM spec for resources
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{stage_dir}         $STAGING
#    %{files_list}        $FILES_LIST
#    %{changelog_date}    $CHANGELOG_DATE
#    %{upstream_tag}      $TAG
# ================================================================

Name:           resources
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Monitor your system resources and processes
License:        GPL-3.0-only
BuildArch:      x86_64
URL:            https://apps.gnome.org/Resources/

Requires:       gtk4
Requires:       libadwaita
Requires:       dmidecode

%description
Resources is a simple yet powerful monitor for your system resources and
processes. It displays CPU, memory, GPU, NPU, network, disk, and battery
usage with graphs, and can list and terminate running applications.

%install
cp -a "%{stage_dir}/." "%{buildroot}/"

%files -f %{files_list}

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build from tag %{upstream_tag}
