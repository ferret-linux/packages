#!/bin/bash
# =============================================================================
#  anarchy-nvim/build.sh  —  Anarchy's LazyVim setup with its plugins
#
#  Lays the nvim folder of the Anarchy repo (pinned commit) over the LazyVim
#  starter (pinned commit and checksum), fetches every plugin, treesitter
#  parser and Mason tool it installs at startup, and ships the result under
#  /usr/share/anarchy-nvim. /etc/xdg/nvim/sysinit.vim copies it into a user's
#  home on their first Neovim launch with no config of their own.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../.github/scripts/nvr.sh"
source "$SCRIPT_DIR/../.github/scripts/anarchy-src.sh"

ANARCHY_COMMIT=6142a97e2ec0bd1e42d12bbe4d9069ed8a85bfd8
STARTER_COMMIT=803bc181d7c0d6d5eeba9274d9be49b287294d99
STARTER_SHA256=b580d0bdb1654342dcf9f24fa1d4584bb91046a06dc1b6c866cbd06719b9dc7a
RELEASE=1

info() { echo "[•] $*"; }
ok()   { echo "[✓] $*"; }
die()  { echo "[✗] $*" >&2; exit 1; }

if ! (( NVR_MODE )); then
    rm -rf /root
    mkdir -p /root/
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

# 1 — Source and version: the pinned commit's date, and its hash
# =============================================================================
info "Fetching nvim at ${ANARCHY_COMMIT:0:12}..."
fetch_anarchy "$ANARCHY_COMMIT" "$WORKDIR/anarchy" nvim
NVIM_SRC="$WORKDIR/anarchy/nvim"
VERSION=$(TZ=UTC git -C "$WORKDIR/anarchy" log -1 --date=format-local:%Y.%m.%d --format=%cd)
FULL_RELEASE="${RELEASE}.git${ANARCHY_COMMIT:0:7}.mink"
ok "anarchy-nvim ${VERSION}-${FULL_RELEASE}"

emit_nvr anarchy-nvim "$VERSION" "$FULL_RELEASE" "$NVR_ARCH"
nvr_done

# 2 — Assemble the config in an isolated home and fetch what it installs
# =============================================================================
info "Installing build dependencies..."
dnf install -y -q --setopt=install_weak_deps=False \
    rpm-build neovim git-core nodejs npm tree-sitter-cli gcc make unzip tar gzip

export HOME="$WORKDIR/home"
export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"

info "Downloading the LazyVim starter at ${STARTER_COMMIT:0:12}..."
curl -fsSL "https://github.com/LazyVim/starter/archive/${STARTER_COMMIT}.tar.gz" -o "$WORKDIR/starter.tar.gz"
echo "${STARTER_SHA256}  $WORKDIR/starter.tar.gz" | sha256sum -c - || die "LazyVim starter checksum mismatch"
tar -xf "$WORKDIR/starter.tar.gz" -C "$WORKDIR"
cp -a "$WORKDIR/starter-${STARTER_COMMIT}" "$XDG_CONFIG_HOME/nvim"
rm -rf "$XDG_CONFIG_HOME/nvim/.git"
cp -a "$NVIM_SRC/config/." "$XDG_CONFIG_HOME/nvim/"

info "Installing plugins..."
nvim --headless "+Lazy! sync" +qa

# A headless sync quits while LazyVim's treesitter parsers and Mason tools are
# still installing, so a second start waits for both.
cat > "$WORKDIR/prefetch.lua" <<'LUA'
local Config = require("lazy.core.config")
local Plugin = require("lazy.core.plugin")
local function opts(name)
  local plugin = Config.plugins[name]
  return plugin and Plugin.values(plugin, "opts", false) or {}
end

-- LazyVim starts installing the same parsers itself, and an install that
-- collides with its own fails; so check every parser afterwards, and retry
-- the missing ones once the first round is over.
local parsers = opts("nvim-treesitter").ensure_installed or {}
local function missing()
  local installed = {}
  for _, lang in ipairs(require("nvim-treesitter.config").get_installed("parsers")) do
    installed[lang] = true
  end
  return vim.tbl_filter(function(lang) return not installed[lang] end, parsers)
end
for _ = 1, 3 do
  local todo = missing()
  if #todo == 0 then break end
  require("nvim-treesitter").install(todo, { summary = true }):wait(1800000)
end
if #missing() > 0 then
  io.stderr:write("treesitter parsers missing: " .. table.concat(missing(), " ") .. "\n")
  vim.cmd("cquit")
end

local tools = opts("mason.nvim").ensure_installed or {}
local registry = require("mason-registry")
local refreshed = false
registry.refresh(function() refreshed = true end)
vim.wait(300000, function() return refreshed end, 200)
for _, name in ipairs(tools) do
  local pkg = registry.get_package(name)
  if not pkg:is_installed() and not pkg:is_installing() then pkg:install() end
end
local done = vim.wait(1800000, function()
  for _, name in ipairs(tools) do
    if not registry.get_package(name):is_installed() then return false end
  end
  return true
end, 500)
if not done then
  io.stderr:write("Mason tools did not finish installing\n")
  vim.cmd("cquit")
end
io.stdout:write(#parsers .. " parsers, tools: " .. table.concat(tools, " ") .. "\n")
vim.cmd("qa!")
LUA
info "Installing treesitter parsers and Mason tools..."
nvim --headless "+luafile $WORKDIR/prefetch.lua"

# 3 — Slim the plugin repos
# =============================================================================
# Keep each plugin a git checkout lazy can update, but cut it to its checked-out
# tip and drop test suites (sparse checkout, so the restore below keeps them
# out). Keep refs/remotes/origin/HEAD: lazy resolves the default branch of a
# plugin parked on a detached HEAD through it. lazy clones with a blob filter,
# which marks the pack as a promisor gc refuses to prune; the repos are shallow
# at their tips now, so the markers go and gc runs for real.
info "Slimming plugin repos..."
for dir in "$XDG_DATA_HOME"/nvim/lazy/*/; do
    [[ -d "$dir/.git" ]] || continue
    git -C "$dir" sparse-checkout set --no-cone '/*' '!/test/' '!/tests/' '!/spec/'
    git -C "$dir" for-each-ref --format='%(refname)' refs/remotes refs/tags |
        while IFS= read -r ref; do
            [[ $ref == refs/remotes/origin/HEAD ]] && continue
            git -C "$dir" update-ref -d "$ref"
        done
    rm -f "$dir/.git/FETCH_HEAD" "$dir/.git/ORIG_HEAD"
    {
        git -C "$dir" rev-parse HEAD
        git -C "$dir" for-each-ref --format='%(objectname)' refs/heads
    } | sort -u > "$dir/.git/shallow"
    git -C "$dir" reflog expire --expire=all --all
    git -C "$dir" config --unset-all remote.origin.promisor || true
    git -C "$dir" config --unset-all remote.origin.partialclonefilter || true
    rm -f "$dir/.git/objects/pack/"*.promisor "$dir/.git/objects/info/commit-graph"
    rm -rf "$dir/.git/objects/info/commit-graphs"
    git -C "$dir" -c gc.writeCommitGraph=false gc --prune=now --quiet
done

# 4 — Stage
# =============================================================================
STAGE="$WORKDIR/stage"
SHARE="$STAGE/usr/share/anarchy-nvim"
install -d "$SHARE"
cp -a "$XDG_CONFIG_HOME/nvim" "$SHARE/config"
cp -a "$XDG_DATA_HOME/nvim" "$SHARE/data"
# Readable by every user; X keeps the execute bit of files that had it, like
# the Mason tools. Then restore each plugin's own modes from git, so a copy
# starts as a clean checkout.
chmod -R u=rwX,go=rX "$SHARE"
for dir in "$SHARE"/data/lazy/*/; do
    [[ -d "$dir/.git" ]] || continue
    git --git-dir="$dir/.git" --work-tree="$dir" restore .
done
install -Dm755 "$NVIM_SRC/bin/anarchy-nvim-setup" "$STAGE/usr/bin/anarchy-nvim-setup"
install -Dm644 "$NVIM_SRC/sysinit.vim" "$STAGE/etc/xdg/nvim/sysinit.vim"
install -Dm644 "$NVIM_SRC/NOTICE" "$STAGE/usr/share/licenses/anarchy-nvim/NOTICE"
install -Dm644 "$NVIM_SRC/README.md" "$STAGE/usr/share/doc/anarchy-nvim/README.md"
du -sh "$SHARE"

# 5 — RPM
# =============================================================================
RPMBUILD="$WORKDIR/rpmbuild"
mkdir -p "$RPMBUILD"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
cat > "$RPMBUILD/SPECS/anarchy-nvim.spec" <<SPEC
%global debug_package %{nil}
# Plugins, parsers and Mason tools ship exactly as fetched: no stripping,
# bytecompiling or shebang rewriting, and no dependencies read off their
# scripts.
%global __os_install_post %{nil}
AutoReqProv:    no

Name:           anarchy-nvim
Version:        ${VERSION}
Release:        ${FULL_RELEASE}%{?dist}
Summary:        Anarchy's LazyVim setup for Neovim, with its plugins
License:        MIT AND Apache-2.0
URL:            https://github.com/itzNOELdev/anarchy/tree/main/nvim
Requires:       neovim
Requires:       git-core
Recommends:     ripgrep
Recommends:     fd-find
Recommends:     tree-sitter-cli

%description
LazyVim with Anarchy's options, transparency, a colorscheme for every
Anarchy theme and live theme switching, its plugins, treesitter parsers and
Mason tools included so it works offline. Neovim copies it into a user's home
on their first launch with no config of their own.

%install
cp -a "$STAGE/." %{buildroot}/

%files
/usr/bin/anarchy-nvim-setup
/usr/share/anarchy-nvim
%dir /etc/xdg/nvim
%config(noreplace) /etc/xdg/nvim/sysinit.vim
%license /usr/share/licenses/anarchy-nvim/NOTICE
%doc /usr/share/doc/anarchy-nvim/README.md

%changelog
* $(date '+%a %b %d %Y') packages <actions@github.com> - ${VERSION}-${FULL_RELEASE}
- Automated build
SPEC

rpmbuild --define "_topdir $RPMBUILD" -bb "$RPMBUILD/SPECS/anarchy-nvim.spec" 2>&1
RPM_FILE=$(find "$RPMBUILD/RPMS" -name "anarchy-nvim-*.rpm" | head -1)
[[ -f "$RPM_FILE" ]] || die "RPM not found after build"
cp "$RPM_FILE" /output/
ok "RPM ready: /output/$(basename "$RPM_FILE")"
