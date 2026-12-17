# ================================================================
#  usage.spec — RPM spec for usage
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{binary}            $BINARY
#    %{src_dir}           $SRC
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}

Name:           usage
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Specification for command-line interfaces, and its CLI
License:        MIT
URL:            %{upstream_url}

%description
usage reads a spec describing a command's arguments and flags, and turns it
into shell completions, documentation and argument parsing.

%install
install -Dm755 "%{binary}" %{buildroot}/usr/bin/usage
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/usage/LICENSE

%files
/usr/bin/usage
%license /usr/share/licenses/usage/LICENSE

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
