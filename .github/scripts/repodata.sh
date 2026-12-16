#!/bin/bash
# =============================================================================
#  repodata.sh <manifest> <built-dir> <repo-dir>
#
#  Builds repodata in <repo-dir> for exactly the files <manifest> names:
#  copied from <built-dir> when built in this run, fetched from the pkgs-rpm
#  release otherwise. Each file's location is the release's download URL.
#  Needs gh (GH_TOKEN), createrepo_c and GITHUB_REPOSITORY.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
(($# == 3)) || {
  echo "usage: $0 <manifest> <built-dir> <repo-dir>" >&2
  exit 2
}
manifest=$1 built=$2 repo=$3
scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

rm -rf "$repo"
mkdir -p "$repo"
keep=$(mktemp)
have=$(mktemp)
trap 'rm -f "$keep" "$have"' EXIT
python3 "$scripts/resolve.py" assets --manifest "$manifest" > "$keep"

patterns=()
while IFS= read -r asset; do
  if [[ -f $built/$asset ]]; then
    cp "$built/$asset" "$repo/"
  else
    patterns+=(--pattern "$asset")
  fi
done < "$keep"
if ((${#patterns[@]} > 0)); then
  gh release download pkgs-rpm --repo "${GITHUB_REPOSITORY:?}" --dir "$repo" "${patterns[@]}"
fi

sort -o "$keep" "$keep"
find "$repo" -maxdepth 1 -name '*.rpm' -printf '%f\n' >"$have"
sort -o "$have" "$have"
missing=$(comm -23 "$keep" "$have")
if [[ -n $missing ]]; then
  echo "not in the release:" >&2
  echo "$missing" >&2
  exit 1
fi
createrepo_c --baseurl "https://github.com/${GITHUB_REPOSITORY:?}/releases/download/pkgs-rpm/" "$repo"
