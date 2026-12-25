# ================================================================
#  nushell.spec — RPM spec for nushell
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{binary}            $BINARY
#    %{src_dir}           $SRC
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}

Name:           nushell
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        A shell that works on structured data
License:        MIT
URL:            %{upstream_url}

%description
Nushell passes tables and records between commands instead of text, so output
can be filtered, sorted and reshaped without parsing it.

%install
install -Dm755 "%{binary}" %{buildroot}/usr/bin/nu
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/nushell/LICENSE

%files
/usr/bin/nu
%license /usr/share/licenses/nushell/LICENSE

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
