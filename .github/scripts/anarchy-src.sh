#!/usr/bin/env bash
# =============================================================================
#  anarchy-src.sh — sources from the Anarchy monorepo for a package build.sh
#
#  Sourced by build.sh. Anarchy keeps its soft forks (snare, pelt, burrow, kit,
#  collar, warren) and its Neovim setup as folders of one repository, so a
#  package fetches only its folders, at the commit its build.sh pins. Bumping
#  that pin is how a change in Anarchy reaches its RPM.
#
#  ANARCHY_GIT overrides the repository, e.g. file:///anarchy to build from a
#  local checkout.
# =============================================================================

ANARCHY_GIT="${ANARCHY_GIT:-https://github.com/itzNOELdev/anarchy.git}"

# fetch_anarchy <commit> <dest> <folder>...
# Checks out only the named folders of the pinned commit into <dest>.
fetch_anarchy() {
    local commit="$1" dest="$2"
    shift 2
    if ! command -v git >/dev/null; then
        dnf install -y -q git-core --setopt=install_weak_deps=False
    fi
    git init -q "$dest"
    git -C "$dest" remote add origin "$ANARCHY_GIT"
    git -C "$dest" sparse-checkout set "$@"
    git -C "$dest" fetch -q --depth 1 --filter=blob:none origin "$commit"
    git -C "$dest" checkout -q FETCH_HEAD
}

# anarchy_snapshot <dest>
# Prints the pinned commit's date and hash (20261212gite9665bb) for a Release:
# a new pin gives a new NVR even when the upstream version stays the same.
anarchy_snapshot() {
    TZ=UTC git -C "$1" log -1 --abbrev=7 --date=format-local:%Y%m%d --format='%cdgit%h'
}

# anarchy_trees <dest> <folder>...
# Prints folder=<git tree> for each folder, comma-separated: the app's source
# identity, which a pin bump that leaves the folders alone does not change.
anarchy_trees() {
    local dest="$1" folder out=()
    shift
    for folder in "$@"; do
        out+=("$folder=$(git -C "$dest" rev-parse "HEAD:$folder")") || return 1
    done
    local IFS=,
    printf '%s\n' "${out[*]}"
}
