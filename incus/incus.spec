# ================================================================
#  incus.spec — RPM spec for incus
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{stage_dir}         $STAGE
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}

Name:           incus
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        System containers and virtual machines
License:        Apache-2.0
URL:            https://linuxcontainers.org/incus
Requires:       incus-client = %{version}-%{release}
Requires:       (container-selinux >= 2.245.0 if selinux-policy)
Requires:       attr
Requires:       dnsmasq
Requires:       iptables, ebtables
Requires:       (nftables if iptables-nft)
Requires:       lxcfs
Requires:       rsync
Requires:       shadow-utils
Requires:       skopeo
Requires:       squashfs-tools
Requires:       tar
Requires:       xdelta
Requires:       xz
%{?systemd_requires}
# The agent virtual machines are given is in this package.
Provides:       incus-agent = %{version}-%{release}
Obsoletes:      incus-agent < %{version}-%{release}
Obsoletes:      incus-selinux < 6.19.1-4

%description
Incus runs whole Linux systems in containers and virtual machines, on one
computer or a cluster. This is its daemon.

%package client
Summary:        Command line client for Incus

%description client
The incus command, for managing containers and virtual machines on this
computer or another.

%package tools
Summary:        Migration and benchmark tools for Incus
Requires:       incus%{?_isa} = %{version}-%{release}

%description tools
Moves physical machines, virtual machines and LXC containers into Incus,
shifts file owners between ID ranges, and measures how fast containers start.

%install
cp -a "%{stage_dir}/." %{buildroot}/
install -d -m0700 %{buildroot}/var/cache/incus %{buildroot}/var/log/incus
install -d -m0711 %{buildroot}/var/lib/incus
%find_lang incus

%post
%systemd_post incus.socket
%systemd_post incus.service
%systemd_post incus-startup.service
%systemd_post incus-user.socket
%systemd_post incus-user.service

%preun
%systemd_preun incus.socket
%systemd_preun incus.service
%systemd_preun incus-startup.service
%systemd_preun incus-user.socket
%systemd_preun incus-user.service

%postun
%systemd_postun_with_restart incus.socket
%systemd_postun_with_restart incus.service
%systemd_postun_with_restart incus-user.socket
%systemd_postun_with_restart incus-user.service

%files
%config(noreplace) /etc/dnsmasq.d/incus.conf
/usr/bin/incus-agent
/usr/libexec/incus
/usr/lib/sysctl.d/10-incus-inotify.conf
/usr/lib/systemd/system/incus*
/usr/lib/sysusers.d/incus.conf
/usr/lib/tmpfiles.d/incus.conf
/usr/share/man/man1/incusd*.1*
%attr(700,root,root) %dir /var/cache/incus
%attr(700,root,root) %dir /var/log/incus
%attr(711,root,root) %dir /var/lib/incus
%license /usr/share/licenses/incus/COPYING

%files client -f incus.lang
/usr/bin/incus
/usr/share/bash-completion/completions/incus
/usr/share/fish/vendor_completions.d/incus.fish
/usr/share/zsh/site-functions/_incus
/usr/share/man/man1/incus.1*
/usr/share/man/man1/incus.*.1*
%license /usr/share/licenses/incus/COPYING

%files tools
/usr/bin/fuidshift
/usr/bin/incus-benchmark
/usr/bin/incus-migrate
/usr/bin/lxc-to-incus
%license /usr/share/licenses/incus/COPYING

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
