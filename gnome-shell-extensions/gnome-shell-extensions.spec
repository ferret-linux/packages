# ================================================================
#  gnome-shell-extensions.spec — RPM spec for gnome-shell-extensions
#  Rendered by build.sh with spec_from, which defines:
#    %{rpm_name}          $RPM_NAME
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{pkg_name}          $NAME
#    %{pkg_license}       $LICENSE
#    %{homepage_link}     $HOMEPAGE_LINK
#    %{description_text}  $DESCRIPTION (written to a file: several lines)
#    %{stage_dir}         $STAGING
#    %{files_list}        $FILES_LIST
#    %{changelog_date}    $CHANGELOG_DATE
#    %{pk}                $PK
# ================================================================

Name:           gnome-shell-extension-%{rpm_name}
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        %{pkg_name}
License:        %{pkg_license}
BuildArch:      noarch
URL:            %{homepage_link}

Requires:       gnome-shell

%description
%(cat %{description_text})

%install
cp -a "%{stage_dir}/." "%{buildroot}/"

%files -f %{files_list}

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build from extensions.gnome.org (pk=%{pk}, version=%{pkg_version})
