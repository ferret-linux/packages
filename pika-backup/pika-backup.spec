# ================================================================
#  pika-backup.spec — RPM spec for pika-backup
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{stage_dir}         $STAGING
#    %{files_list}        $FILES_LIST
#    %{changelog_date}    $CHANGELOG_DATE
#    %{upstream_tag}      $TAG
# ================================================================

Name:           pika-backup
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Simple backups based on borg
License:        GPL-3.0-only
BuildArch:      x86_64
URL:            https://apps.gnome.org/PikaBackup/

Requires:       borgbackup
Requires:       gtk4
Requires:       libadwaita

%description
Pika Backup is designed to save your personal data and does not support
complete system recovery. It is powered by the well-tested BorgBackup software.

%install
cp -a "%{stage_dir}/." "%{buildroot}/"

%files -f %{files_list}

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build from tag %{upstream_tag}
