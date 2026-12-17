# ================================================================
#  nerdctl.spec — RPM spec for nerdctl
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VER
#    %{pkg_release}       $RELEASE
#    %{changelog_date}    $CHANGELOG_DATE
#    %{upstream_tag}      $TAG
# ================================================================

Name:           nerdctl
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Docker-compatible CLI for containerd
License:        Apache-2.0
URL:            https://github.com/containerd/nerdctl
BuildArch:      x86_64
Requires:       containernetworking-plugins

Source0:        nerdctl
Source1:        containerd-rootless-setuptool.sh
Source2:        containerd-rootless.sh
Source3:        bash-completion-nerdctl
Source4:        zsh-completion-_nerdctl
Source5:        fish-completion-nerdctl.fish

%description
nerdctl is a Docker-compatible command-line interface for containerd. This
package ships the upstream binary, the upstream rootless helper scripts, and
completions generated at build time. containerd and runc are provided by the
base image; CNI plugins are required for container networking.

%install
install -Dm755 %{SOURCE0} %{buildroot}/usr/bin/nerdctl
install -Dm755 %{SOURCE1} %{buildroot}/usr/bin/containerd-rootless-setuptool.sh
install -Dm755 %{SOURCE2} %{buildroot}/usr/bin/containerd-rootless.sh
install -Dm644 %{SOURCE3} %{buildroot}/usr/share/bash-completion/completions/nerdctl
install -Dm644 %{SOURCE4} %{buildroot}/usr/share/zsh/site-functions/_nerdctl
install -Dm644 %{SOURCE5} %{buildroot}/usr/share/fish/vendor_completions.d/nerdctl.fish

%files
/usr/bin/nerdctl
/usr/bin/containerd-rootless-setuptool.sh
/usr/bin/containerd-rootless.sh
/usr/share/bash-completion/completions/nerdctl
/usr/share/zsh/site-functions/_nerdctl
/usr/share/fish/vendor_completions.d/nerdctl.fish

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-1
- Automated build from %{upstream_tag}
