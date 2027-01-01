#!/bin/bash
# A recipe that republishes from Terra, for lib-test.sh.
set -euo pipefail
shopt -s inherit_errexit
# shellcheck source=../../../lib.sh
source "${REYNARD_LIB:?}"
dnf install -y -q --setopt=install_weak_deps=False dnf5-plugins
terra_repo
republish_dnf terra-release
describe_done
