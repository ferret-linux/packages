# ================================================================
#  zoxide.spec — RPM spec for zoxide
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{binary}            $BINARY
#    %{src_dir}           $SRC
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}

Name:           zoxide
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        A smarter cd that remembers the folders you use
License:        MIT
URL:            %{upstream_url}

%description
zoxide keeps track of the folders you visit, so a few letters of a name are
enough to go back to one.

%install
install -Dm755 "%{binary}" %{buildroot}/usr/bin/zoxide
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/zoxide/LICENSE
install -Dm644 -t %{buildroot}/usr/share/man/man1 "%{src_dir}"/man/man1/*.1
install -Dm644 "%{src_dir}/contrib/completions/_zoxide" %{buildroot}/usr/share/zsh/site-functions/_zoxide
install -Dm644 "%{src_dir}/contrib/completions/zoxide.bash" %{buildroot}/usr/share/bash-completion/completions/zoxide.bash
install -Dm644 "%{src_dir}/contrib/completions/zoxide.fish" %{buildroot}/usr/share/fish/vendor_completions.d/zoxide.fish

%files
/usr/bin/zoxide
/usr/share/man/man1/zoxide*.1*
/usr/share/zsh/site-functions/_zoxide
/usr/share/bash-completion/completions/zoxide.bash
/usr/share/fish/vendor_completions.d/zoxide.fish
%license /usr/share/licenses/zoxide/LICENSE

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
