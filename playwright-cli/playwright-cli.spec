# ================================================================
#  playwright-cli.spec — RPM spec for playwright-cli
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{stage_dir}         $STAGE
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}
%global __brp_mangle_shebangs %{nil}

Name:           playwright-cli
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Browser automation from the command line, for coding agents
License:        Apache-2.0
URL:            https://github.com/microsoft/playwright-cli
BuildArch:      noarch
Requires:       nodejs

%description
playwright-cli drives a browser from the command line with Playwright, so a
coding agent can open pages, click, type and take snapshots.

%install
cp -a "%{stage_dir}/." %{buildroot}/

%files
/usr/bin/playwright-cli
/usr/lib/node_modules/@playwright
/usr/share/licenses/playwright-cli

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
