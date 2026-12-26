# ================================================================
#  try.spec — RPM spec for try
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{src_dir}           $SRC
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

Name:           try
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Fresh, dated directories for quick experiments
License:        MIT
URL:            %{upstream_url}
BuildArch:      noarch
Requires:       ruby
Requires:       rubygem-io-console

%description
try makes a dated directory for each experiment and finds old ones again
with fuzzy search, so throwaway code has somewhere to live.

%install
install -Dm755 "%{src_dir}/try.rb" %{buildroot}/usr/lib/try/try.rb
install -Dm644 "%{src_dir}/lib/tui.rb" %{buildroot}/usr/lib/try/lib/tui.rb
install -Dm644 "%{src_dir}/lib/fuzzy.rb" %{buildroot}/usr/lib/try/lib/fuzzy.rb
install -d %{buildroot}/usr/bin
ln -s /usr/lib/try/try.rb %{buildroot}/usr/bin/try
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/try/LICENSE

%files
/usr/bin/try
/usr/lib/try
%license /usr/share/licenses/try/LICENSE

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
