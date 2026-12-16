#!/bin/bash
# =============================================================================
#  run-recipe.sh <describe|build> <package> <outdir>
#
#  Runs one recipe in a fresh build container, the same way for the probe and
#  for the build: recipes enable repos and install packages, so sharing a
#  container between packages would leak state.
#
#    describe  writes <outdir>/describe.tsv, starting with the sha256 of the
#              recipe's folder
#    build     writes the RPMs to <outdir>; needs RELEASE_N
#
#  CONTAINER (docker), BUILD_IMAGE and RECIPES (the folder holding
#  <package>/build.sh, the repository root by default) override the defaults.
# =============================================================================
set -euo pipefail

usage() {
  echo "usage: $0 describe|build <package> <outdir>" >&2
  exit 2
}

(($# == 3)) || usage
mode=$1 package=$2 out=$3
[[ $mode == "describe" || $mode == "build" ]] || usage

scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
recipes=${RECIPES:-$(cd "$scripts/../.." && pwd)}
container=${CONTAINER:-docker}
image=${BUILD_IMAGE:-quay.io/fedora/fedora-bootc:latest}
recipe="$recipes/$package/build.sh"
[[ -f $recipe ]] || {
  echo "no recipe at $recipe" >&2
  exit 1
}

mkdir -p "$out"
out=$(cd "$out" && pwd)
if [[ $mode == "describe" ]]; then
  rm -f "$out/describe.tsv"
  mount=(-v "$out:/describe")
else
  [[ ${RELEASE_N:-} =~ ^[0-9]+$ ]] || {
    echo "build needs RELEASE_N" >&2
    exit 1
  }
  mount=(-v "$out:/output")
fi

"$container" run --rm \
  -e GITHUB_TOKEN -e RELEASE_N \
  -e FERRET_LIB=/helpers/lib.sh -e DESCRIBE_OUT=/describe/describe.tsv \
  -v "$recipes:/repo:ro" -v "$scripts:/helpers:ro" "${mount[@]}" \
  "$image" bash "/repo/$package/build.sh" "$mode"

if [[ $mode == "describe" ]]; then
  # The whole recipe folder: helper files beside build.sh are part of it.
  recipe_hash=$(cd "${recipe%/build.sh}" && find . -type f -print0 | LC_ALL=C sort -z |
    xargs -0 sha256sum | sha256sum | cut -d' ' -f1)
  [[ -s $out/describe.tsv ]] || {
    echo "$package described nothing" >&2
    exit 1
  }
  {
    printf 'recipe\t%s\n' "$recipe_hash"
    cat "$out/describe.tsv"
  } >"$out/describe.tsv.new"
  mv "$out/describe.tsv.new" "$out/describe.tsv"
fi
