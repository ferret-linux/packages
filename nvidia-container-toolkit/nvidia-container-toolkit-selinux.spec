# ================================================================
#  nvidia-container-toolkit-selinux.spec — RPM spec for nvidia-container-toolkit
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
# ================================================================

Name:           nvidia-container-toolkit-selinux
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        NVIDIA Container Toolkit SELinux Policy
License:        MIT
URL:            https://github.com/NVIDIA/nvidia-container-toolkit
BuildArch:      noarch
Source0:        nvidia-container.pp
Source1:        LICENSE-dgx-selinux
Source2:        README-dgx-selinux.md

# Upstream RPMs carry a plain "-1" release with no dist tag.
Requires:       nvidia-container-toolkit = %{version}-1
Requires:       (container-selinux >= 2.213 if selinux-policy-targeted)
Requires:       policycoreutils
Requires:       selinux-policy

%description
SELinux policy to enable the NVIDIA Container Toolkit to use the GPU.
Built from NVIDIA's official dgx-selinux sources. Enables the
container_use_xserver_devices boolean on install and restores it on removal,
and provides the nvidia_container_t type for restrictive GPU containers.

%install
mkdir -p %{buildroot}%{_datadir}/selinux/packages/targeted
mkdir -p %{buildroot}%{_docdir}/%{name}
mkdir -p %{buildroot}%{_licensedir}/%{name}
install -m 0644 %{SOURCE0} %{buildroot}%{_datadir}/selinux/packages/targeted/nvidia-container.pp
install -m 0644 %{SOURCE2} %{buildroot}%{_docdir}/%{name}/dgx-selinux-README.md
install -m 0644 %{SOURCE1} %{buildroot}%{_licensedir}/%{name}/LICENSE-dgx-selinux

%post
if [ $1 -eq 1 ]; then
    if grep -q '0 0' /sys/fs/selinux/booleans/container_use_xserver_devices 2>/dev/null; then
        install -m 0755 -vd /var/lib/rpm-state/nvidia-container-toolkit/
        touch /var/lib/rpm-state/nvidia-container-toolkit/managed-selinux-bool-xserver
        setsebool -P container_use_xserver_devices 1 || :
    fi
fi

if [ -e /etc/selinux/config ]; then
    . /etc/selinux/config
fi
_policytype=${SELINUXTYPE:-targeted}
if [ "${_policytype}" = targeted ]; then
    rm -rf /var/lib/selinux/${_policytype}/active/modules/400/extra_varrun || :
    semodule -n -s ${_policytype} -X 200 -i %{_datadir}/selinux/packages/targeted/nvidia-container.pp || :
    selinuxenabled && load_policy || :
    /usr/libexec/selinux/varrun-convert.sh ${_policytype} || :
fi

%postun
if [ $1 -eq 0 ]; then
    if [ -f /var/lib/rpm-state/nvidia-container-toolkit/managed-selinux-bool-xserver ]; then
        setsebool -P container_use_xserver_devices 0 || :
        rm -f /var/lib/rpm-state/nvidia-container-toolkit/managed-selinux-bool-xserver
    fi
    if [ -e /etc/selinux/config ]; then
        . /etc/selinux/config
    fi
    _policytype=${SELINUXTYPE:-targeted}
    if [ "${_policytype}" = targeted ]; then
        rm -rf /var/lib/selinux/${_policytype}/active/modules/400/extra_varrun || :
        semodule -n -X 200 -s ${_policytype} -r nvidia-container &>/dev/null || :
        selinuxenabled && load_policy || :
        /usr/libexec/selinux/varrun-convert.sh ${_policytype} || :
    fi
fi

%files
%{_datadir}/selinux/packages/targeted/nvidia-container.pp
%{_docdir}/%{name}/dgx-selinux-README.md
%{_licensedir}/%{name}/LICENSE-dgx-selinux

%changelog
* %(date '+%a %b %d %Y') Reynard Linux <reynard-linux> - %{version}-1
- Package NVIDIA dgx-selinux policy for the Container Toolkit
