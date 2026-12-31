#!/bin/bash
# =============================================================================
#  describe-all.sh <outdir> [package...]
#
#  Describes every recipe here and every app in the reynard repo's
#  packaging/pins (or the named ones) into <outdir>/<package>.tsv, JOBS (4)
#  at a time. One that fails is tried twice more, RETRY_AFTER (60) seconds
#  apart, as it is mostly a server that is away for a moment. Fails if any still
#  fails, so a plan is never made from a partial set: a package left out would
#  look removed.
#
#  REYNARD_PINS names the pins file; without it, main's is fetched into
#  <outdir>/../reynard-pins and used for every package.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
out=${1:?usage: describe-all.sh <outdir> [package...]}
shift
scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
recipes=${RECIPES:-$(cd "$scripts/../.." && pwd)}
mkdir -p "$out"
out=$(cd "$out" && pwd)
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT

if [[ -z ${REYNARD_PINS:-} ]]; then
  REYNARD_PINS="$out/../reynard-pins"
  gh api -H 'Accept: application/vnd.github.raw' \
    'repos/reynard-linux/reynard/contents/packaging/pins?ref=main' > "$REYNARD_PINS"
fi
pins_dir=$(dirname "$REYNARD_PINS")
pins_dir=$(cd "$pins_dir" && pwd)
REYNARD_PINS=$pins_dir/${REYNARD_PINS##*/}
export REYNARD_PINS

all=()
for recipe in "$recipes"/*/build.sh; do
  package=${recipe%/build.sh}
  all+=("${package##*/}")
done
# No pins at all is fine.
pins=$(grep -E '^[a-z0-9-]+ [0-9a-f]{40}$' "$REYNARD_PINS") || true
while read -r key _; do
  [[ -n $key ]] || continue
  if [[ -f $recipes/$key/build.sh ]]; then
    echo "packaging/pins names $key, which is also a recipe here" >&2
    exit 1
  fi
  all+=("$key")
done <<<"$pins"

wanted=$(printf '%s\n' "$@")
packages=()
for package in "${all[@]}"; do
  if (($# > 0)) && ! grep -qxF "$package" <<<"$wanted"; then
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

missing=("${packages[@]}")
for try in 1 2 3; do
  if ((try > 1)); then
    echo "trying again in ${RETRY_AFTER:-60} seconds: ${missing[*]}" >&2
    sleep "${RETRY_AFTER:-60}"
  fi
  # shellcheck disable=SC2016 # $1 is the inner bash's argument
  printf '%s\n' "${missing[@]}" | xargs -P "${JOBS:-4}" -I{} bash -c 'describe_one "$1"' _ {}

  missing=()
  for package in "${packages[@]}"; do
    [[ -s $out/$package.tsv ]] || missing+=("$package")
  done
  ((${#missing[@]} > 0)) || break
done
if ((${#missing[@]} > 0)); then
  echo "not described: ${missing[*]}" >&2
  exit 1
fi
echo "described ${#packages[@]} packages"
