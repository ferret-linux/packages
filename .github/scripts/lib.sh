#!/bin/bash
# =============================================================================
#  lib.sh — the helpers every package recipe sources
#
#  A recipe is a bash script run in a fresh build container as
#
#      bash build.sh describe     # say what it would build, and from what
#      bash build.sh build        # build it into /output
#
#  and starts with `source "${FERRET_LIB:?}"`. The runner (run-recipe.sh) sets
#  FERRET_LIB, DESCRIBE_OUT (describe) and RELEASE_N (build).
#
#  describe runs the recipe's top half: version lookups, downloads, repo set-up
#  and `build_deps`, each recording what the build would use, up to
#  `describe_done`, which ends the script. build runs the same lines (so the
#  two can't drift apart), then the rest. resolve.py fingerprints a
#  description; a changed fingerprint is a rebuild at a release only resolve.py
#  chooses (`mink_release`).
#
#  Anarchy's apps keep their recipes in the anarchy repo and use these helpers
#  too, so the names below are an interface between the two repositories:
#
#    describe_rpm NAME VERSION ARCH [INFO]   a built RPM; INFO goes in its release
#    describe_source ID                      what it is built from
#    describe_republish FILE PKGID           an RPM published under upstream's name
#    build_deps SPEC...                      dnf build dependencies; -devel and
#                                            -static ones count as linked libraries
#    republish_dnf PKG...                    republish what dnf resolves, as is
#    dnf_pkgid PKG                           upstream's checksum of what dnf resolves
#    fetch_tarball URL DEST                  download, recording its sha256
#    describe_git_tag URL TAG                record the commit a tag points at
#    git_latest_tag URL                      the highest version tag, without v
#    gh_latest_release OWNER/REPO            latest GitHub release, no leading v
#    npm_latest PACKAGE                      npm's latest version
#    mink_release [INFO]                     the Release: field (build mode)
#    spec_files STAGE                        a %files list for a staged tree
#    describe_done                           end of the describe half
#
#  FERRET_HELPERS is part of every fingerprint: raise it when a helper changes
#  what gets built.
# =============================================================================

[[ -n ${FERRET_HELPERS:-} ]] && return 0
FERRET_HELPERS=1

MODE=${1:-}
case $MODE in
  describe | build) ;;
  *)
    echo "usage: $0 describe|build" >&2
    exit 2
    ;;
esac

source "$(dirname "${BASH_SOURCE[0]}")/rpm-name.sh"

NVR_DIST=$(rpm --eval '%{dist}')
# shellcheck disable=SC2034 # used by the recipes that source this
NVR_ARCH=$(rpm --eval '%{_arch}')

info() { echo "[•] $*"; }
ok() { echo "[✓] $*"; }
die() {
  echo "[✗] $*" >&2
  exit 1
}

_describe() {
  [[ $MODE == "describe" ]] || return 0
  local IFS=$'\t'
  printf '%s\n' "$*" >>"${DESCRIBE_OUT:?DESCRIBE_OUT is not set}"
}

describe_rpm() { _describe rpm "$1" "$2" "$3" "${4:-}"; }
describe_source() { _describe source "$1"; }
describe_republish() { _describe republish "$(sanitize_rpm_name "$1")" "$2"; }

describe_done() {
  if [[ $MODE == "describe" ]]; then
    _describe helpers "$FERRET_HELPERS"
    _describe dist "$NVR_DIST"
    exit 0
  fi
}

# build_deps SPEC...
# Build mode installs every SPEC. Describe mode records the resolved version of
# each -devel or -static one: a library the build links against, whose new
# version means a rebuild. Compilers and tools are left out on purpose, so their
# updates rebuild nothing.
build_deps() {
  if [[ $MODE == "build" ]]; then
    dnf install -y -q --setopt=install_weak_deps=False "$@"
    return
  fi
  local spec name resolved
  for spec in "$@"; do
    name=${spec%% *}
    [[ $name == *-devel || $name == *-static ]] || continue
    resolved=$(dnf repoquery -q --latest-limit=1 --arch x86_64,noarch \
      --qf '%{name}\t%{version}\n' "$spec" 2>/dev/null | head -1)
    # A name like zlib-devel may only be something another package provides.
    [[ -n $resolved ]] || resolved=$(dnf repoquery -q --latest-limit=1 --arch x86_64,noarch \
      --qf '%{name}\t%{version}\n' --whatprovides "$spec" 2>/dev/null | head -1)
    [[ -n $resolved ]] || die "cannot resolve build dependency: $spec"
    _describe link "$resolved"
  done
}

# _repo_pkgids
# Prints "<file>\t<pkgid>" for every package in the enabled repos' cached
# metadata. The pkgid is upstream's checksum of the file, which tells a
# same-name rebuild apart.
_repo_pkgids() {
  # Fedora's own repos ship their metadata as zchunk.
  if compgen -G '/var/cache/libdnf5/*/repodata/*primary.xml.zck' >/dev/null && ! command -v unzck >/dev/null; then
    dnf install -y -q --setopt=install_weak_deps=False zchunk >&2
  fi
  python3 - <<'PY'
import glob, gzip, lzma, os, subprocess, xml.etree.ElementTree as ET
NS = "{http://linux.duke.edu/metadata/common}"
for path in glob.glob("/var/cache/libdnf5/*/repodata/*primary.xml*"):
    if path.endswith(".zck"):
        data = subprocess.run(["unzck", "-c", path], check=True, capture_output=True).stdout
    elif path.endswith(".zst"):
        data = subprocess.run(["zstd", "-dc", path], check=True, capture_output=True).stdout
    elif path.endswith(".gz"):
        data = gzip.open(path).read()
    elif path.endswith(".xz"):
        data = lzma.open(path).read()
    else:
        data = open(path, "rb").read()
    for pkg in ET.fromstring(data).iter(NS + "package"):
        loc = pkg.find(NS + "location")
        csum = pkg.find(NS + "checksum")
        if loc is not None and csum is not None:
            print(os.path.basename(loc.get("href")) + "\t" + csum.text)
PY
}

# _republished_name FILE
# The name a downloaded RPM is published under: an epoch's colon becomes a
# dash, then the shared sanitizer.
_republished_name() {
  sanitize_rpm_name "$(sed -E 's/-([0-9]+):/-\1-/' <<<"$1")"
}

# _dnf_resolved PKG...
# Prints "<file>\t<pkgid>" for each x86_64 or noarch RPM dnf resolves.
_dnf_resolved() {
  local -A pkgids=()
  local urls url file pkgid
  urls=$(dnf download --url --arch x86_64 --arch noarch "$@" 2>/dev/null) ||
    die "dnf cannot resolve: $*"
  while IFS=$'\t' read -r file pkgid; do
    pkgids[$file]=$pkgid
  done < <(_repo_pkgids)
  while IFS= read -r url; do
    [[ -n $url ]] || continue
    file=${url%%\?*}
    file=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.unquote(sys.argv[1]))' "${file##*/}")
    [[ $file == *.src.rpm ]] && continue
    [[ -n ${pkgids[$file]:-} ]] || die "no checksum in the repo metadata for $file"
    printf '%s\t%s\n' "$file" "${pkgids[$file]}"
  done <<<"$urls"
}

# dnf_pkgid PKG
# Upstream's checksum of the RPM dnf resolves for PKG, for a recipe that
# repackages it (helium-drm).
dnf_pkgid() {
  local resolved pkgid
  resolved=$(_dnf_resolved "$1") || exit 1
  pkgid=$(head -1 <<<"$resolved" | cut -f2)
  [[ -n $pkgid ]] || die "dnf resolves nothing for $1"
  printf '%s\n' "$pkgid"
}

# republish_dnf PKG...
# Republishes the x86_64 and noarch RPMs dnf resolves for PKG..., unchanged.
republish_dnf() {
  local file pkgid f clean resolved
  if [[ $MODE == "describe" ]]; then
    resolved=$(_dnf_resolved "$@") || exit 1
    while IFS=$'\t' read -r file pkgid; do
      _describe republish "$(_republished_name "$file")" "$pkgid"
    done <<<"$resolved"
    return
  fi
  dnf download -q --destdir /output --arch x86_64 --arch noarch "$@"
  for f in /output/*.rpm; do
    [[ -f $f ]] || continue
    clean=$(_republished_name "${f##*/}")
    [[ ${f##*/} == "$clean" ]] || mv -- "$f" "/output/$clean"
  done
}

# describe_git_tag URL TAG
# Records the commit TAG points at in the repository at URL, so a moved tag
# counts as a new source.
describe_git_tag() {
  [[ $MODE == "describe" ]] || return 0
  local refs sha
  command -v git >/dev/null || dnf install -y -q --setopt=install_weak_deps=False git-core >&2
  refs=$(git ls-remote "$1" "refs/tags/$2" "refs/tags/$2^{}") || die "cannot list tags of $1"
  # An annotated tag's peeled line names the commit; a lightweight tag has
  # only the one line, which already does.
  sha=$(awk -v ref="refs/tags/$2^{}" '$2 == ref {print $1}' <<<"$refs")
  [[ -n $sha ]] || sha=$(awk -v ref="refs/tags/$2" '$2 == ref {print $1}' <<<"$refs")
  [[ -n $sha ]] || die "$1 has no tag $2"
  describe_source "git:$1@$sha"
}

# fetch_tarball URL DEST
fetch_tarball() {
  local url=$1 dest=$2
  curl -fsSL --retry 3 "$url" -o "$dest" || die "cannot download $url"
  describe_source "tarball:$url@sha256:$(sha256sum "$dest" | cut -d' ' -f1)"
}

_curl_api() {
  local auth=()
  [[ -n ${GITHUB_TOKEN:-} ]] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
  curl -fsSL --retry 3 "${auth[@]}" "$@"
}

# gh_latest_release OWNER/REPO
gh_latest_release() {
  local tag
  tag=$(_curl_api "https://api.github.com/repos/$1/releases/latest" | jq -r '.tag_name // empty') ||
    die "cannot read $1's latest release"
  [[ -n $tag ]] || die "$1 has no release"
  printf '%s\n' "${tag#v}"
}

# npm_latest PACKAGE
# git_latest_tag URL
# Prints the highest plain version tag (v1.2.3 or 1.2.3, no pre-release
# suffix) in the repository at URL, without its v: for projects that tag
# releases without publishing them as GitHub releases.
git_latest_tag() {
  local tags tag
  command -v git >/dev/null || dnf install -y -q --setopt=install_weak_deps=False git-core >&2
  tags=$(git ls-remote --tags --refs "$1") || die "cannot list tags of $1"
  tag=$(sed 's|.*refs/tags/||' <<<"$tags" | grep -E '^v?[0-9]+(\.[0-9]+)*$' | sort -V | tail -1) || true
  [[ -n $tag ]] || die "$1 has no version tag"
  printf '%s\n' "${tag#v}"
}

npm_latest() {
  local version
  version=$(curl -fsSL --retry 3 "https://registry.npmjs.org/${1//\//%2f}" | jq -r '."dist-tags".latest // empty') ||
    die "cannot read $1 from npm"
  [[ -n $version ]] || die "npm has no latest version of $1"
  printf '%s\n' "$version"
}

# mink_release [INFO]
# The Release: field without dist: <N>.<INFO>.mink, or <N>.mink.
mink_release() {
  [[ $MODE == "build" ]] || die "mink_release is for build mode, after describe_done"
  [[ ${RELEASE_N:-} =~ ^[1-9][0-9]*$ ]] || die "RELEASE_N is not set"
  if [[ -n ${1:-} ]]; then
    printf '%s.%s.mink\n' "$RELEASE_N" "$1"
  else
    printf '%s.mink\n' "$RELEASE_N"
  fi
}

# spec_files STAGE
# Every staged file and link, and %dir for each directory no installed package
# already owns.
spec_files() {
  local stage=$1 dir
  (cd "$stage" && find . -mindepth 1 -type d | sed 's|^\.||' | sort) | while read -r dir; do
    rpm -qf "$dir" >/dev/null 2>&1 || echo "%dir $dir"
  done
  (cd "$stage" && find . \( -type f -o -type l \) | sed 's|^\.||' | sort)
}
