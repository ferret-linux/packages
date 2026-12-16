#!/bin/bash
# =============================================================================
#  closure.sh <ferret-repo-url-or-dir> <out-file>
#
#  Checks that every package in the Ferret repo at the given location (a URL,
#  or a local folder holding repodata/) installs: dnf repoclosure, with only
#  the newest build of each package counted, against Fedora and the repos
#  Mink and Anarchy add while building their images. Writes the name of each
#  package that does not, one per line, to <out-file>; exits non-zero only
#  when the check itself cannot run.
#
#  CONTAINER (docker) and BUILD_IMAGE override the defaults.
# =============================================================================
set -euo pipefail

(($# == 2)) || {
  echo "usage: $0 <ferret-repo-url-or-dir> <out-file>" >&2
  exit 2
}
repo=$1 out=$2
container=${CONTAINER:-docker}
image=${BUILD_IMAGE:-quay.io/fedora/fedora-bootc:latest}

mounts=()
if [[ -d $repo ]]; then
  mounts=(-v "$(cd "$repo" && pwd):/ferret:ro")
  baseurl=file:///ferret
else
  baseurl=$repo
fi

log=$(mktemp)
trap 'rm -f "$log"' EXIT

# repoclosure exits non-zero when it finds anything, so its status alone does
# not say whether it ran: the marker line does.
"$container" run --rm "${mounts[@]}" -e BASEURL="$baseurl" "$image" bash -c '
  set -euo pipefail
  dnf install -y -q --setopt=install_weak_deps=False dnf5-plugins >&2
  for file in fedora-multimedia fedora-cdrtools; do
    dnf config-manager addrepo --from-repofile="https://negativo17.org/repos/$file.repo" >&2
  done
  dnf config-manager addrepo --from-repofile=https://ferret-linux.github.io/repo/ferret-kmods.repo >&2
  dnf config-manager addrepo --id=ferret --set=baseurl="$BASEURL" --set=gpgcheck=0 >&2
  dnf makecache -y -q >&2
  echo "closure: ran"
  dnf repoclosure --check ferret --newest 2>&1 || true
' >"$log" || {
  cat "$log" >&2
  exit 1
}
grep -qx "closure: ran" "$log" || {
  cat "$log" >&2
  exit 1
}

# Lines read "package: <name>-<version>-<release>.<arch> from ferret".
sed -n 's/^package: \(.*\) from .*$/\1/p' "$log" | sed -E 's/-[^-]+-[^-]+$//' | LC_ALL=C sort -u >"$out"
if [[ -s $out ]]; then
  echo "do not install:" >&2
  sed 's/^/  /' "$out" >&2
  grep -A8 '^package: ' "$log" >&2 || true
fi
