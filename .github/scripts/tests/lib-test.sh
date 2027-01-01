#!/bin/bash
# Runs the fixture recipes through run-recipe.sh in the build container and
# checks what lib.sh describes and builds. Needs docker or podman (CONTAINER)
# and the network.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scripts=$(dirname "$here")
container=${CONTAINER:-docker}
image=${BUILD_IMAGE:-quay.io/fedora/fedora-bootc:latest}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export RECIPES="$here/fixtures"
failures=0

check() {
  local name=$1
  shift
  if "$@"; then
    echo "ok - $name"
  else
    echo "not ok - $name"
    failures=$((failures + 1))
  fi
}

"$scripts/run-recipe.sh" describe hello "$work/describe" >"$work/describe.log" 2>&1 || cat "$work/describe.log" >&2
d="$work/describe/describe.tsv"
check "describe records the recipe's hash" grep -qP '^recipe\t[0-9a-f]{64}$' "$d"
check "describe lists the built RPM with its info" grep -qxP 'rpm\thello\t1\.0\tnoarch\tfixture' "$d"
check "describe resolves a linked -devel package, provides included" grep -qP '^link\t\S*zlib\S*-devel\t\S+$' "$d"
check "describe leaves build tools out" bash -c "! grep -q '^link.rpm-build' '$d'"
check "describe names the helper version and dist" bash -c "grep -qxP 'helpers\t1' '$d' && grep -qP '^dist\t\.fc[0-9]+$' '$d'"
check "describe records the source" grep -qxP 'source\tgit:fixture@0000000' "$d"

RELEASE_N=3 "$scripts/run-recipe.sh" build hello "$work/build" >"$work/build.log" 2>&1 || cat "$work/build.log" >&2
built=$(cd "$work/build" 2>/dev/null && ls)
check "build writes exactly the RPM at the release it was given" \
  bash -c "[[ '$built' =~ ^hello-1\.0-3\.fixture\.mink\.fc[0-9]+\.noarch\.rpm$ ]]"

"$scripts/run-recipe.sh" describe republish "$work/republish" >"$work/republish.log" 2>&1 || cat "$work/republish.log" >&2
check "republish names the upstream file and its pkgid" \
  grep -qP '^republish\ttzdata-\S+\.noarch\.rpm\t[0-9a-f]{64}$' "$work/republish/describe.tsv"

"$scripts/run-recipe.sh" describe terra "$work/terra" >"$work/terra.log" 2>&1 || cat "$work/terra.log" >&2
check "Terra's packages resolve, its signing key found" \
  grep -qP '^republish\tterra-release-\S+\.noarch\.rpm\t[0-9a-f]{64}$' "$work/terra/describe.tsv"

# A Reynard app: its recipe and code live in the reynard repo, at the commit
# packaging/pins names; a local repository stands in for it.
repo="$work/reynard"
git init -q -b main "$repo"
git -C "$repo" config uploadpack.allowFilter true
git -C "$repo" config uploadpack.allowAnySHA1InWant true
mkdir -p "$repo/app/packaging" "$repo/extra" "$repo/other"
echo 2.5 > "$repo/app/VERSION"
echo extra > "$repo/extra/file"
echo other > "$repo/other/file"
cat > "$repo/app/packaging/build.sh" <<'EOF'
#!/bin/bash
# reynard:folders=extra
set -euo pipefail
shopt -s inherit_errexit
source "${REYNARD_LIB:?}"
[[ -f $SRC/../extra/file && ! -e $SRC/../other ]] || die "wrong folders checked out"
describe_rpm app "$(< "$SRC/VERSION")" noarch "$REYNARD_SNAPSHOT"
describe_done
EOF
git -C "$repo" add -A
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -qm app
# The snapshot is the last commit that changed the app's folders, so moving
# the pin past a commit that leaves them alone changes nothing.
snapshot=$(TZ=UTC git -C "$repo" log -1 --abbrev=7 --date=format-local:%Y%m%d --format='%cdgit%h')
echo more > "$repo/other/file"
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -qam "other only"
commit=$(git -C "$repo" rev-parse HEAD)
app_tree=$(git -C "$repo" rev-parse HEAD:app)
extra_tree=$(git -C "$repo" rev-parse HEAD:extra)
trees="app=$app_tree,extra=$extra_tree"
printf '# pins\napp %s\n' "$commit" > "$work/pins"

REYNARD_GIT="file://$repo" REYNARD_PINS="$work/pins" \
  "$scripts/run-recipe.sh" describe app "$work/app" >"$work/app.log" 2>&1 || cat "$work/app.log" >&2
a="$work/app/describe.tsv"
check "a pinned app is described at the last commit that changed it" grep -qxP "rpm\tapp\t2\.5\tnoarch\t$snapshot" "$a"
check "a pinned app's source is its folders' trees" grep -qxF "$(printf 'source\treynard:%s' "$trees")" "$a"
check "a pinned app's recipe is hashed" grep -qP '^recipe\t[0-9a-f]{64}$' "$a"

printf 'hello %s\n' "$commit" > "$work/clash"
check "a pin named like a recipe here is refused" bash -c "! REYNARD_PINS='$work/clash' '$scripts/describe-all.sh' '$work/all' >/dev/null 2>&1"

# A container that is away the first time each package asks for it.
cat > "$work/flaky" <<'EOF'
#!/bin/bash
for arg in "$@"; do [[ $arg == *:/describe ]] && out=${arg%:/describe}; done
[[ -e $FLAKY/asked ]] || { touch "$FLAKY/asked"; echo "503" >&2; exit 1; }
printf 'rpm\tx\t1\tnoarch\t\n' > "$out/describe.tsv"
EOF
chmod +x "$work/flaky"
: > "$work/no-pins"
check "a package that fails to describe once is tried again" env FLAKY="$work" CONTAINER="$work/flaky" RETRY_AFTER=0 \
  RECIPES="$here/fixtures" REYNARD_PINS="$work/no-pins" "$scripts/describe-all.sh" "$work/again" hello

check "an unknown mode is refused" bash -c "! '$container' run --rm -v '$scripts:/helpers:ro' -v '$here/fixtures:/repo:ro' \
  -e REYNARD_LIB=/helpers/lib.sh '$image' bash /repo/hello/build.sh bogus >/dev/null 2>&1"

exit $((failures > 0))
