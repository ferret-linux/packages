#!/bin/bash
# =============================================================================
#  run-recipe.sh <describe|build> <package> <outdir>
#
#  Runs one recipe in a fresh build container, the same way to describe and
#  to build: recipes enable repos and install packages, so sharing a
#  container between packages would leak state.
#
#    describe  writes <outdir>/describe.tsv, starting with the sha256 of the
#              recipe's folder
#    build     writes the RPMs to <outdir>; needs RELEASE_N
#
#  A package is a recipe here (<package>/build.sh) or one of Reynard's apps:
#  a folder named in the reynard repo's packaging/pins (the file REYNARD_PINS
#  names), whose recipe is <folder>/packaging/build.sh at the pinned commit.
#  The app's folder, and any its recipe names on a `# reynard:folders=` line,
#  are checked out alone and mounted at /src; the recipe gets SRC,
#  REYNARD_COMMIT and REYNARD_SNAPSHOT (the date and hash of the last commit
#  that changed those folders, 20261216git31e0a30, so a pin moved past
#  commits that leave them alone changes nothing), and the description gets
#  the folders' git trees as its source.
#
#  CONTAINER (docker), BUILD_IMAGE, RECIPES (the folder holding
#  <package>/build.sh, the repository root by default) and REYNARD_GIT (the
#  reynard repository) override the defaults.
# =============================================================================
set -euo pipefail

shopt -s inherit_errexit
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
reynard_git=${REYNARD_GIT:-https://github.com/reynard-linux/reynard.git}

work=$(mktemp -d)
# A docker build may leave root-owned files in the checkout; the runner is
# thrown away anyway.
trap 'rm -rf "$work" 2>/dev/null || true' EXIT

env=(-e GITHUB_TOKEN -e RELEASE_N -e REYNARD_LIB=/helpers/lib.sh -e DESCRIBE_OUT=/describe/describe.tsv)
if [[ -f $recipes/$package/build.sh ]]; then
  recipe_dir="$recipes/$package"
  mounts=(-v "$recipes:/repo:ro")
  entry="/repo/$package/build.sh"
  source_line=""
else
  commit=$(awk -v key="$package" '$1 == key { print $2 }' "${REYNARD_PINS:-/dev/null}")
  [[ $commit =~ ^[0-9a-f]{40}$ ]] || {
    echo "no recipe at $recipes/$package/build.sh and no pin for $package" >&2
    exit 1
  }
  src="$work/reynard"
  git init -q "$src"
  git -C "$src" remote add origin "$reynard_git"
  git -C "$src" sparse-checkout set "$package"
  # The history without file contents, for the last commit that changed
  # the app's folders.
  git -C "$src" fetch -q --filter=blob:none origin "$commit"
  git -C "$src" checkout -q FETCH_HEAD
  recipe_dir="$src/$package/packaging"
  [[ -f $recipe_dir/build.sh ]] || {
    echo "$package/packaging/build.sh is missing at $commit" >&2
    exit 1
  }
  folders=("$package")
  extra=$(sed -n 's/^# reynard:folders=//p' "$recipe_dir/build.sh" | head -1)
  if [[ -n $extra ]]; then
    IFS=, read -ra more <<<"$extra"
    folders+=("${more[@]}")
    git -C "$src" sparse-checkout set "${folders[@]}"
  fi
  trees=()
  for folder in "${folders[@]}"; do
    trees+=("$folder=$(git -C "$src" rev-parse "HEAD:$folder")")
  done
  source_line="reynard:$(IFS=,; echo "${trees[*]}")"
  snapshot=$(TZ=UTC git -C "$src" log -1 --abbrev=7 --date=format-local:%Y%m%d --format='%cdgit%h' \
    HEAD -- "${folders[@]}")
  # Fresh per run, so the recipe may build inside it.
  mounts=(-v "$src:/src")
  env+=(-e "SRC=/src/$package" -e "REYNARD_COMMIT=$commit" -e "REYNARD_SNAPSHOT=$snapshot")
  entry="/src/$package/packaging/build.sh"
fi

mkdir -p "$out"
out=$(cd "$out" && pwd)
if [[ $mode == "describe" ]]; then
  rm -f "$out/describe.tsv"
  mounts+=(-v "$out:/describe")
else
  [[ ${RELEASE_N:-} =~ ^[0-9]+$ ]] || {
    echo "build needs RELEASE_N" >&2
    exit 1
  }
  mounts+=(-v "$out:/output")
fi

"$container" run --rm "${env[@]}" -v "$scripts:/helpers:ro" "${mounts[@]}" \
  "$image" bash "$entry" "$mode"

if [[ $mode == "describe" ]]; then
  # The whole recipe folder: helper files beside build.sh are part of it.
  recipe_hash=$(cd "$recipe_dir" && find . -type f -print0 | LC_ALL=C sort -z |
    xargs -0 sha256sum | sha256sum | cut -d' ' -f1)
  [[ -s $out/describe.tsv ]] || {
    echo "$package described nothing" >&2
    exit 1
  }
  {
    printf 'recipe\t%s\n' "$recipe_hash"
    if [[ -n $source_line ]]; then
      printf 'source\t%s\n' "$source_line"
    fi
    cat "$out/describe.tsv"
  } >"$out/describe.tsv.new"
  mv "$out/describe.tsv.new" "$out/describe.tsv"
fi
