# ================================================================
#  otter.spec — RPM spec for zutils-rs
#  Rendered by build.sh with spec_from, which defines:
#    %{otter_tag}         $OTTER_TAG
#    %{pkg_release}       $RELEASE
#    %{otter_workdir}     $OTTER_WORKDIR
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

Name:           otter
Version:        %{otter_tag}
Release:        %{pkg_release}%{?dist}
Summary:        Spin up host-integrated container environments
License:        GPL-3.0-only
BuildArch:      x86_64
URL:            https://github.com/reynard-linux/otter

%description
Otter is a container environment manager for host-integrated containers that
come pre-configured, opinionated, and ready to go. Works with Docker, Podman,
and nerdctl.

%install
install -Dm755 "%{otter_workdir}/src/otter/bin/otter" %{buildroot}/usr/bin/otter
install -Dm644 "%{otter_workdir}/src/otter/completions/otter.bash" %{buildroot}/usr/share/bash-completion/completions/otter
install -Dm644 "%{otter_workdir}/src/otter/completions/otter.zsh"  %{buildroot}/usr/share/zsh/site-functions/_otter
install -Dm644 "%{otter_workdir}/src/otter/completions/otter.fish" %{buildroot}/usr/share/fish/vendor_completions.d/otter.fish

%files
/usr/bin/otter
/usr/share/bash-completion/completions/otter
/usr/share/zsh/site-functions/_otter
/usr/share/fish/vendor_completions.d/otter.fish

%changelog
* %{changelog_date} packages <actions@github.com> - %{otter_tag}-%{pkg_release}
- Automated build from tag %{otter_tag}
