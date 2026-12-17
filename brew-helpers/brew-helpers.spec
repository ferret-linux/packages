# ================================================================
#  brew-helpers.spec — RPM spec for brew-helpers
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_name}          $NAME
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

Name:           %{pkg_name}
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Tiny Homebrew lifecycle helpers for mink-os
License:        MIT
URL:            https://brew.sh
BuildArch:      x86_64
Requires:       bash
Requires:       python3
Requires:       curl
Requires:       git
Requires:       gum

Source0:        brew-install
Source1:        brew-uninstall
Source2:        brew-upgrade
Source3:        brew-cleanup
Source4:        bash-completion-brew
Source5:        zsh-completion-_brew
Source6:        fish-completion-brew.fish

%description
Small, user-driven helpers for Homebrew on mink-os: install, upgrade, clean,
and uninstall. Homebrew itself is installed on demand from the official
upstream installer and lives outside the immutable image.

%install
install -Dm755 %{SOURCE0} %{buildroot}/usr/bin/brew-install
install -Dm755 %{SOURCE1} %{buildroot}/usr/bin/brew-uninstall
install -Dm755 %{SOURCE2} %{buildroot}/usr/bin/brew-upgrade
install -Dm755 %{SOURCE3} %{buildroot}/usr/bin/brew-cleanup
install -Dm644 %{SOURCE4} %{buildroot}/usr/share/bash-completion/completions/brew
install -Dm644 %{SOURCE5} %{buildroot}/usr/share/zsh/site-functions/_brew
install -Dm644 %{SOURCE6} %{buildroot}/usr/share/fish/vendor_completions.d/brew.fish

%files
/usr/bin/brew-install
/usr/bin/brew-uninstall
/usr/bin/brew-upgrade
/usr/bin/brew-cleanup
/usr/share/bash-completion/completions/brew
/usr/share/zsh/site-functions/_brew
/usr/share/fish/vendor_completions.d/brew.fish

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
