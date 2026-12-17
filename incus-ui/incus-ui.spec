# ================================================================
#  incus-ui.spec — RPM spec for incus-ui
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{github_repo}       $GITHUB_REPO
#    %{stage_dir}         $STAGING
#    %{files_list}        $FILES_LIST
#    %{changelog_date}    $CHANGELOG_DATE
#    %{upstream_tag}      $TAG
# ================================================================

Name:           incus-ui
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Incus web management UI
# Based on the Canonical LXD UI (AGPL-3.0), rebranded for Incus
License:        AGPL-3.0-only
BuildArch:      noarch
URL:            https://github.com/%{github_repo}

Requires:       incus

%description
Web-based graphical user interface for managing Incus containers
and virtual machines. Based on the Canonical LXD UI, rebranded for
Incus. Works with Fedora's stock incus package.

After installing, restart the incus service to activate the UI:
  systemctl restart incus.service

The UI is then accessible through the Incus HTTPS API endpoint.

%install
cp -a "%{stage_dir}/." "%{buildroot}/"

%files -f %{files_list}

%post
%systemd_post incus.service

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build from tag %{upstream_tag}
