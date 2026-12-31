#!/bin/bash
# A republishing recipe for lib-test.sh.
set -euo pipefail
shopt -s inherit_errexit
# shellcheck source=../../../lib.sh
source "${REYNARD_LIB:?}"

republish_dnf tzdata
describe_done
