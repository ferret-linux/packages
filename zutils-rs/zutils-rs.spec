# ================================================================
#  zutils-rs.spec — RPM spec for zutils-rs
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_name}          $NAME
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{pkg_summary}       $SUMMARY
#    %{build_arch}        $BUILD_ARCH
#    %{description_text}  $DESCRIPTION (written to a file: several lines)
#    %{binary}            $BINARY
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

Name:           %{pkg_name}
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        %{pkg_summary}
License:        MPL-2.0
BuildArch:      %{build_arch}
URL:            https://github.com/zodium-project/%{pkg_name}-rs

%description
%(cat %{description_text})

%install
install -Dm755 "%{binary}" %{buildroot}/usr/bin/%{pkg_name}

%files
/usr/bin/%{pkg_name}

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
