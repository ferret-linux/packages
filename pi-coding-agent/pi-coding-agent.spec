# ================================================================
#  pi-coding-agent.spec — RPM spec for pi-coding-agent
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{stage_dir}         $STAGE
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}
%global __brp_mangle_shebangs %{nil}

Name:           pi-coding-agent
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        A coding agent for the terminal
License:        MIT
URL:            https://github.com/earendil-works/pi
# npm's packages carry prebuilt helpers for other systems too.
%global __requires_exclude_from ^/usr/lib/node_modules/.*$
%global __provides_exclude_from ^/usr/lib/node_modules/.*$
Requires:       nodejs

%description
Pi is a small coding agent for the terminal that is extended with TypeScript
extensions, skills, prompt templates and themes.

%install
cp -a "%{stage_dir}/." %{buildroot}/

%files
/usr/bin/pi
/usr/lib/node_modules/@earendil-works

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
