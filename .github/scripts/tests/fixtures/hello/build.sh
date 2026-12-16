#!/bin/bash
# A tiny recipe for lib-test.sh: one noarch RPM built against a -devel package.
set -euo pipefail
shopt -s inherit_errexit
# shellcheck source=../../../lib.sh
source "${FERRET_LIB:?}"

build_deps rpm-build zlib-devel
describe_source git:fixture@0000000
describe_rpm hello 1.0 noarch fixture
describe_done

STAGE=$(mktemp -d)
install -Dm755 "$(dirname "${BASH_SOURCE[0]}")/hello.sh" "$STAGE/usr/bin/hello"
RPMBUILD=$(mktemp -d)
mkdir -p "$RPMBUILD/SPECS"
RELEASE=$(mink_release fixture)
FILES=$(spec_files "$STAGE")
cat > "$RPMBUILD/SPECS/hello.spec" <<SPEC
Name:           hello
Version:        1.0
Release:        ${RELEASE}%{?dist}
Summary:        Says hello
License:        MIT
BuildArch:      noarch

%description
Says hello.

%install
cp -a "$STAGE/." %{buildroot}/

%files
${FILES}
SPEC
rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/hello.spec" >/dev/null
cp "$RPMBUILD"/RPMS/noarch/hello-*.rpm /output/
