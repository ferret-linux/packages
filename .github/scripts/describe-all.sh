#!/bin/bash
# =============================================================================
#  describe-all.sh <outdir> [package...]
#
#  Describes every recipe (or the named ones) into <outdir>/<package>.tsv,
#  JOBS (4) at a time. Fails if any recipe fails to describe, so a plan is
#  never made from a partial set: a package left out would look removed.
# =============================================================================
set -euo pipefail

out=${1:?usage: describe-all.sh <outdir> [package...]}
shift
scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
recipes=${RECIPES:-$(cd "$scripts/../.." && pwd)}
mkdir -p "$out"
out=$(cd "$out" && pwd)
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT

packages=()
for recipe in "$recipes"/*/build.sh; do
  package=${recipe%/build.sh}
  package=${package##*/}
  if (($# > 0)) && ! printf '%s\n' "$@" | grep -qxF "$package"; then
    continue
  fi
  packages+=("$package")
done
((${#packages[@]} > 0)) || {
  echo "no recipes to describe" >&2
  exit 1
}

describe_one() {
  local package=$1 tmp
  tmp=$(mktemp -d)
  if "$scripts/run-recipe.sh" describe "$package" "$tmp" >"$logs/$package.log" 2>&1; then
    cp "$tmp/describe.tsv" "$out/$package.tsv"
    echo "described $package"
  else
    echo "FAILED to describe $package" >&2
    sed 's/^/  /' "$logs/$package.log" >&2
  fi
  rm -rf "$tmp"
}
export -f describe_one
export scripts out logs RECIPES="$recipes"

printf '%s\n' "${packages[@]}" | xargs -P "${JOBS:-4}" -I{} bash -c 'describe_one "$1"' _ {}

missing=()
for package in "${packages[@]}"; do
  [[ -s $out/$package.tsv ]] || missing+=("$package")
done
if ((${#missing[@]} > 0)); then
  echo "not described: ${missing[*]}" >&2
  exit 1
fi
echo "described ${#packages[@]} packages"
