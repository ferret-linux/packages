#!/bin/bash
# A republishing recipe for lib-test.sh.
set -euo pipefail
source "${FERRET_LIB:?}"

republish_dnf tzdata
describe_done
