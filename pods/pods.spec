# ================================================================
#  pods.spec — RPM spec for pods
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{stage_dir}         $STAGING
#    %{files_list}        $FILES_LIST
#    %{changelog_date}    $CHANGELOG_DATE
#    %{upstream_tag}      $TAG
# ================================================================

Name:           pods
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        A frontend for Podman and Docker
License:        GPL-3.0-or-later
BuildArch:      x86_64
URL:            https://github.com/marhkb/pods

Requires:       gtk4
Requires:       libadwaita
Requires:       gtksourceview5
Requires:       vte291-gtk4
Requires:       podman

%description
Pods is a frontend for Podman and Docker. It uses libadwaita for its user
interface and strives to meet the design principles of GNOME. It allows you
to manage images, containers and pods, view logs, monitor processes, and
control the full container lifecycle.

%install
cp -a "%{stage_dir}/." "%{buildroot}/"

%files -f %{files_list}

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build from tag %{upstream_tag}
