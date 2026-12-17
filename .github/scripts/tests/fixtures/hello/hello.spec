# ================================================================
#  hello.spec — RPM spec for hello
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_release}       $RELEASE
#    %{stage_dir}         $STAGE
#    %{files_list}        $FILES
# ================================================================

Name:           hello
Version:        1.0
Release:        %{pkg_release}%{?dist}
Summary:        Says hello
License:        MIT
BuildArch:      noarch

%description
Says hello.

%install
cp -a "%{stage_dir}/." %{buildroot}/

%files -f %{files_list}
