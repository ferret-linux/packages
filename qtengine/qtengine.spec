# ================================================================
#  qtengine.spec — RPM spec for qtengine (one per Qt version)
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_name}          $name
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{pkg_summary}       $summary
#    %{upstream_url}      $URL
#    %{stage_dir}         $stage
#    %{files_list}        $files
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}

Name:           %{pkg_name}
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        %{pkg_summary}
License:        BSD-2-Clause
URL:            %{upstream_url}

%description
qtengine is a Qt platform theme and style configured from one JSON file,
taking its colours from KDE colour schemes.

%install
cp -a "%{stage_dir}/." %{buildroot}/

%files -f %{files_list}

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
