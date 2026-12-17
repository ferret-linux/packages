# ================================================================
#  herdr.spec — RPM spec for herdr
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{binary}            $BINARY
#    %{src_dir}           $SRC
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}

Name:           herdr
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Terminal workspace manager for coding agents
License:        Apache-2.0
URL:            %{upstream_url}

%description
herdr runs coding agents side by side in terminal workspaces, and shows which
of them are working, waiting or done.

%install
install -Dm755 "%{binary}" %{buildroot}/usr/bin/herdr
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/herdr/LICENSE

%files
/usr/bin/herdr
%license /usr/share/licenses/herdr/LICENSE

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
