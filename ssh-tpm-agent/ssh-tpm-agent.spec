# ================================================================
#  ssh-tpm-agent.spec — RPM spec for ssh-tpm-agent
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{stage_dir}         $STAGE
#    %{files_list}        $FILES
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}

Name:           ssh-tpm-agent
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        SSH agent with keys sealed in the TPM
License:        MIT
URL:            %{upstream_url}

%description
ssh-tpm-agent is an SSH agent whose keys are created inside the TPM and never
leave it, with tools to make, add and use them, and to keep host keys there.

%install
cp -a "%{stage_dir}/." %{buildroot}/

%files -f %{files_list}

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
