# ================================================================
#  homebrew.spec — RPM spec for Homebrew, ready to use
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_name}          $NAME
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

Name:           %{pkg_name}
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Homebrew, ready for everyone on the computer
License:        BSD-2-Clause AND MPL-2.0 AND (Ruby OR BSD-2-Clause) AND Apache-2.0
URL:            https://brew.sh
BuildArch:      x86_64
BuildRequires:  systemd-rpm-macros
Requires:       bash
Requires:       bubblewrap
Requires:       curl
Requires:       file
Requires:       git-core
Requires:       jq
Requires:       polkit
Requires:       procps-ng
Requires:       tar
Requires:       util-linux
Requires:       zstd
Obsoletes:      brew-helpers < 8

%description
Homebrew as it was when this package was built, unpacked to
/home/linuxbrew/.linuxbrew, the one place its ready-made software works from,
when the computer first starts. From then on it updates itself. It belongs to
an account of its own, linuxbrew: administrators install with it, everyone runs
what is installed, and brew-repair puts it back in order.

%install
s=%{_sourcedir}
install -Dm755 $s/brew %{buildroot}/usr/bin/brew
install -Dm755 $s/brew-repair %{buildroot}/usr/bin/brew-repair
install -Dm755 $s/as-owner %{buildroot}/usr/libexec/homebrew/as-owner
install -Dm755 $s/look-up %{buildroot}/usr/libexec/homebrew/look-up
install -Dm755 $s/setup %{buildroot}/usr/libexec/homebrew/setup
install -Dm755 $s/update %{buildroot}/usr/libexec/homebrew/update
install -Dm644 $s/homebrew.tar.zst %{buildroot}/usr/share/homebrew/homebrew.tar.zst
install -Dm644 $s/LICENSE.txt %{buildroot}/usr/share/licenses/homebrew/LICENSE.txt
install -Dm644 $s/homebrew.sysusers %{buildroot}/usr/lib/sysusers.d/homebrew.conf
install -Dm644 $s/homebrew-setup.service %{buildroot}/usr/lib/systemd/system/homebrew-setup.service
install -Dm644 $s/homebrew-update.service %{buildroot}/usr/lib/systemd/system/homebrew-update.service
install -Dm644 $s/homebrew-update.timer %{buildroot}/usr/lib/systemd/system/homebrew-update.timer
install -Dm644 $s/80-homebrew.preset %{buildroot}/usr/lib/systemd/system-preset/80-homebrew.preset
install -Dm644 $s/org.reynardlinux.homebrew.policy %{buildroot}/usr/share/polkit-1/actions/org.reynardlinux.homebrew.policy
install -Dm644 $s/49-homebrew.rules %{buildroot}/usr/share/polkit-1/rules.d/49-homebrew.rules
install -Dm644 $s/profile.sh %{buildroot}/etc/profile.d/homebrew.sh
install -Dm644 $s/homebrew.fish %{buildroot}/usr/share/fish/vendor_conf.d/homebrew.fish
install -Dm644 $s/60-homebrew-fonts.conf %{buildroot}/usr/share/fontconfig/conf.avail/60-homebrew-fonts.conf
install -dm755 %{buildroot}/etc/fonts/conf.d
ln -s ../../../usr/share/fontconfig/conf.avail/60-homebrew-fonts.conf %{buildroot}/etc/fonts/conf.d/60-homebrew-fonts.conf
install -Dm644 $s/brew.env %{buildroot}/etc/homebrew/brew.env
install -Dm644 $s/bash-completion-brew %{buildroot}/usr/share/bash-completion/completions/brew
install -Dm644 $s/zsh-completion-_brew %{buildroot}/usr/share/zsh/site-functions/_brew
install -Dm644 $s/fish-completion-brew.fish %{buildroot}/usr/share/fish/vendor_completions.d/brew.fish

%post
%systemd_post homebrew-setup.service homebrew-update.timer

%preun
%systemd_preun homebrew-setup.service homebrew-update.timer

%files
%license /usr/share/licenses/homebrew/LICENSE.txt
/usr/bin/brew
/usr/bin/brew-repair
/usr/libexec/homebrew/
/usr/share/homebrew/
/usr/lib/sysusers.d/homebrew.conf
/usr/lib/systemd/system/homebrew-setup.service
/usr/lib/systemd/system/homebrew-update.service
/usr/lib/systemd/system/homebrew-update.timer
/usr/lib/systemd/system-preset/80-homebrew.preset
/usr/share/polkit-1/actions/org.reynardlinux.homebrew.policy
/usr/share/polkit-1/rules.d/49-homebrew.rules
/etc/profile.d/homebrew.sh
/usr/share/fish/vendor_conf.d/homebrew.fish
/usr/share/fontconfig/conf.avail/60-homebrew-fonts.conf
/etc/fonts/conf.d/60-homebrew-fonts.conf
%dir /etc/homebrew
%config(noreplace) /etc/homebrew/brew.env
/usr/share/bash-completion/completions/brew
/usr/share/zsh/site-functions/_brew
/usr/share/fish/vendor_completions.d/brew.fish

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
