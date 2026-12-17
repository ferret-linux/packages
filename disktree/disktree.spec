# ================================================================
#  disktree.spec — RPM spec for disktree
#  Rendered by build.sh with spec_from, which defines:
#    %{pkg_version}       $VERSION
#    %{pkg_release}       $RELEASE
#    %{upstream_url}      $URL
#    %{src_dir}           $SRC
#    %{work_dir}          $WORKDIR
#    %{changelog_date}    $CHANGELOG_DATE
# ================================================================

%global debug_package %{nil}
%global __strip /bin/true

Name:           disktree
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        Find what is using a disk, mark what should go, remove it
License:        MIT
URL:            %{upstream_url}
# Loaded at runtime rather than linked.
Requires:       libwayland-client
Requires:       libglvnd-egl
Requires:       vulkan-loader
Requires:       hicolor-icon-theme

%description
disktree scans a volume and draws it as a treemap, so the largest files and
folders are easy to find, mark and remove.

%install
install -Dm755 "%{src_dir}/disktree" %{buildroot}/usr/bin/disktree
install -Dm644 "%{work_dir}/disktree.desktop" %{buildroot}/usr/share/applications/disktree.desktop
install -Dm644 "%{src_dir}/disktree.svg" %{buildroot}/usr/share/icons/hicolor/scalable/apps/disktree.svg
install -Dm644 "%{src_dir}/LICENSE" %{buildroot}/usr/share/licenses/disktree/LICENSE
install -Dm644 "%{src_dir}/README.md" %{buildroot}/usr/share/doc/disktree/README.md

%files
/usr/bin/disktree
/usr/share/applications/disktree.desktop
/usr/share/icons/hicolor/scalable/apps/disktree.svg
%license /usr/share/licenses/disktree/LICENSE
%doc /usr/share/doc/disktree/README.md

%changelog
* %{changelog_date} packages <actions@github.com> - %{pkg_version}-%{pkg_release}
- Automated build
