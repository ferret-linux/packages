#!/bin/bash
# =============================================================================
#  closure.sh <reynard-repo-url-or-dir> <out-file>
#
#  Checks that every package in the Reynard repo at the given location (a URL,
#  or a local folder holding repodata/) installs: dnf repoclosure, with only
#  the newest build of each package counted, against Fedora and the repos
#  Mink and Reynard add while building their images. Writes the name of each
#  package that does not, one per line, to <out-file>; exits non-zero only
#  when the check itself cannot run.
#
#  CONTAINER (docker) and BUILD_IMAGE override the defaults.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
(($# == 2)) || {
  echo "usage: $0 <reynard-repo-url-or-dir> <out-file>" >&2
  exit 2
}
repo=$1 out=$2
container=${CONTAINER:-docker}
image=${BUILD_IMAGE:-quay.io/fedora/fedora-bootc:latest}

mounts=()
if [[ -d $repo ]]; then
  mounts=(-v "$(cd "$repo" && pwd):/reynard:ro")
  baseurl=file:///reynard
else
  baseurl=$repo
fi

log=$(mktemp)
trap 'rm -f "$log"' EXIT

# One look at every package, into $log. Fails when it could not be taken.
# repoclosure exits non-zero when it finds anything, so its status alone does
# not say whether it ran: the marker lines and the packages it names do.
check() {
  local status
  # shellcheck disable=SC2016 # the script runs, and expands, inside the container
  "$container" run --rm "${mounts[@]}" -e BASEURL="$baseurl" "$image" bash -c '
  set -euo pipefail
  dnf install -y -q --setopt=install_weak_deps=False dnf5-plugins >&2
  for file in fedora-multimedia fedora-cdrtools fedora-nvidia; do
    dnf config-manager addrepo --from-repofile="https://negativo17.org/repos/$file.repo" >&2
  done
  dnf config-manager addrepo --from-repofile=https://reynard-linux.github.io/repo/reynard-kmods.repo >&2
  dnf config-manager addrepo --id=reynard --set=baseurl="$BASEURL" --set=gpgcheck=0 >&2
  dnf makecache -y -q >&2
  echo "closure: ran"
  status=0
  dnf repoclosure --check reynard --newest 2>&1 || status=$?
  echo "closure: exit $status"
' >"$log" || return 1
  status=$(sed -n 's/^closure: exit \([0-9]*\)$/\1/p' "$log")
  grep -qx "closure: ran" "$log" && [[ -n $status ]] &&
    { [[ $status == 0 ]] || grep -q '^package: ' "$log"; }
}

# A mirror that is slow for a minute would otherwise throw away every package
# the run has built.
for attempt in 1 2 3; do
  # shellcheck disable=SC2310 # its failure is what the loop is for
  check && break
  echo "the closure check did not run (attempt $attempt of 3):" >&2
  cat "$log" >&2
  ((attempt < 3)) || exit 1
  sleep "${CLOSURE_RETRY_WAIT:-60}"
done

# Lines read "package: <name>-<version>-<release>.<arch> from reynard".
sed -n 's/^package: \(.*\) from .*$/\1/p' "$log" | sed -E 's/-[^-]+-[^-]+$//' | LC_ALL=C sort -u >"$out"
if [[ -s $out ]]; then
  echo "do not install:" >&2
  sed 's/^/  /' "$out" >&2
  grep -A8 '^package: ' "$log" >&2 || true
fi
