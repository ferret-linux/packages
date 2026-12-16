#!/usr/bin/env python3
"""Decide what a package run builds, and record what it published.

Every recipe describes what it would build and from what (lib.sh's describe
mode). This script fingerprints each description and compares it with the
manifest the last run published beside the repodata:

  plan      which packages to build, why, and at which release number
  finalize  the manifest of what this run publishes, assets named by content
  assets    every asset name a manifest references
  prune     release assets nothing references any more

A release only ever counts up: a rebuild at the same upstream version gets the
next number, a new version starts again at 1, and the number is always above
every release of that name-version already uploaded, so a stale manifest can
never reuse a file name. Standard library only; tests in test_resolve.py.
"""

import argparse
import hashlib
import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path


# --- versions and names -----------------------------------------------------

def _isalnum(c):
    return c.isascii() and c.isalnum()


def rpmvercmp(a, b):
    """rpm's version comparison: 1 if a is newer, -1 if b is, 0 if equal."""
    if a == b:
        return 0
    i = j = 0
    la, lb = len(a), len(b)
    while i < la or j < lb:
        while i < la and not _isalnum(a[i]) and a[i] not in "~^":
            i += 1
        while j < lb and not _isalnum(b[j]) and b[j] not in "~^":
            j += 1
        ca = a[i] if i < la else ""
        cb = b[j] if j < lb else ""
        if ca == "~" or cb == "~":
            if ca != "~":
                return 1
            if cb != "~":
                return -1
            i += 1
            j += 1
            continue
        if ca == "^" or cb == "^":
            if not ca:
                return -1
            if not cb:
                return 1
            if ca != "^":
                return 1
            if cb != "^":
                return -1
            i += 1
            j += 1
            continue
        if not (ca and cb):
            break
        isnum = ca.isdigit()
        test = (lambda c: c.isascii() and c.isdigit()) if isnum else (lambda c: c.isascii() and c.isalpha())
        si = i
        while i < la and test(a[i]):
            i += 1
        sj = j
        while j < lb and test(b[j]):
            j += 1
        sa, sb = a[si:i], b[sj:j]
        if not sb:
            return 1 if isnum else -1
        if isnum:
            sa, sb = sa.lstrip("0"), sb.lstrip("0")
            if len(sa) != len(sb):
                return 1 if len(sa) > len(sb) else -1
        if sa != sb:
            return 1 if sa > sb else -1
    if i >= la and j >= lb:
        return 0
    return -1 if i >= la else 1


def sanitize(name):
    """The asset spelling rpm-name.sh gives a file name (epochs and ^ out)."""
    name = re.sub(r"^[0-9]*:", "", name)
    name = re.sub(r"-[0-9]*:", "-", name, count=1)
    return name.replace("^", "-")


def release(n, info):
    return f"{n}.{info}.mink" if info else f"{n}.mink"


# --- descriptions -----------------------------------------------------------

@dataclass
class Describe:
    rpms: list = field(default_factory=list)        # (name, version, arch, info)
    republish: dict = field(default_factory=dict)   # filename -> upstream pkgid
    source: list = field(default_factory=list)
    links: dict = field(default_factory=dict)       # -devel name -> version
    recipe: str = ""
    helpers: int = 0
    dist: str = ""


def parse_describe(text):
    d = Describe()
    for lineno, line in enumerate(text.splitlines(), 1):
        if not line.strip():
            continue
        kind, *f = line.split("\t")
        if kind == "rpm" and len(f) in (3, 4):
            d.rpms.append((f[0], f[1], f[2], f[3] if len(f) == 4 else ""))
        elif kind == "republish" and len(f) == 2:
            d.republish[sanitize(f[0])] = f[1]
        elif kind == "source" and len(f) == 1:
            d.source.append(f[0])
        elif kind == "link" and len(f) == 2:
            d.links[f[0]] = f[1]
        elif kind == "recipe" and len(f) == 1:
            d.recipe = f[0]
        elif kind == "helpers" and len(f) == 1:
            d.helpers = int(f[0])
        elif kind == "dist" and len(f) == 1:
            d.dist = f[0]
        else:
            raise ValueError(f"line {lineno}: cannot read {line!r}")
    if not d.rpms and not d.republish:
        raise ValueError("describes no RPMs")
    if not d.recipe:
        raise ValueError("has no recipe line")
    return d


def fingerprint(d):
    data = {
        "recipe": d.recipe,
        "helpers": d.helpers,
        "source": sorted(d.source),
        "links": sorted(d.links.items()),
        "rpms": sorted(list(r) for r in d.rpms),
        "republish": sorted(d.republish.items()),
    }
    return hashlib.sha256(json.dumps(data, sort_keys=True).encode()).hexdigest()


def expected_names(d, n):
    built = [sanitize(f"{name}-{ver}-{release(n, info)}{d.dist}.{arch}.rpm") for name, ver, arch, info in d.rpms]
    return built + list(d.republish)


def entry(d, n):
    """A manifest entry for d built at n, before its assets are known."""
    return {
        "fingerprint": fingerprint(d),
        "n": n,
        "recipe": d.recipe,
        "helpers": d.helpers,
        "source": list(d.source),
        "links": dict(d.links),
        "rpms": [list(r) for r in d.rpms],
        "republish": dict(d.republish),
    }


# --- planning ---------------------------------------------------------------

def _reasons(prev, d):
    reasons = []
    old_versions = {r[0]: r[1] for r in prev.get("rpms", [])}
    new_versions = {r[0]: r[1] for r in d.rpms}
    for name, ver in new_versions.items():
        old = old_versions.get(name)
        if old is None:
            reasons.append(f"new RPM: {name}")
        elif old != ver:
            reasons.append(f"new upstream version: {name} {old} → {ver}")
    for name in old_versions.keys() - new_versions.keys():
        reasons.append(f"RPM dropped: {name}")

    old_files = prev.get("republish", {})
    for f, pkgid in d.republish.items():
        if f not in old_files:
            reasons.append(f"new upstream version: {f}")
        elif old_files[f] != pkgid:
            reasons.append(f"upstream bytes changed: {f}")
    versioned = bool(reasons)

    old_links = prev.get("links", {})
    for name in sorted(old_links.keys() | d.links.keys()):
        old, new = old_links.get(name), d.links.get(name)
        if old != new:
            reasons.append(f"library moved: {name} {old or 'none'} → {new or 'none'}")
    if prev.get("recipe") != d.recipe:
        reasons.append("recipe changed")
    if prev.get("helpers") != d.helpers:
        reasons.append("helpers changed")
    # A new version brings a new source with it; say only what explains it.
    if sorted(prev.get("source", [])) != sorted(d.source) and not versioned:
        anarchy = any(s.startswith("anarchy:") for s in d.source)
        reasons.append("pin moved" if anarchy else "source changed")
    return reasons or ["build inputs changed"]


def _published_floor(name, version, published):
    prefix = sanitize(f"{name}-{version}-")
    floor = 0
    for asset in published:
        if asset.startswith(prefix):
            m = re.match(r"(\d+)\.", asset[len(prefix):])
            if m:
                floor = max(floor, int(m.group(1)))
    return floor


def _next_n(prev, d, published):
    if not d.rpms:
        return 0
    n = 1
    if prev and prev.get("n"):
        same = {(r[0], r[1]) for r in prev.get("rpms", [])} == {(r[0], r[1]) for r in d.rpms}
        if same:
            n = prev["n"] + 1
    for name, ver, _arch, _info in d.rpms:
        n = max(n, _published_floor(name, ver, published) + 1)
    return n


def _backwards(prev, d):
    old_versions = {r[0]: r[1] for r in prev.get("rpms", [])}
    for name, ver, _arch, _info in d.rpms:
        old = old_versions.get(name)
        if old is not None and rpmvercmp(ver, old) < 0:
            return f"upstream version went backwards: {name} {old} → {ver}"
    return None


def plan(manifest, describes, published, forced, broken):
    previous = (manifest or {}).get("packages", {})
    packages = {}
    for key in sorted(describes):
        d = describes[key]
        prev = previous.get(key)
        if prev is not None:
            backwards = _backwards(prev, d)
            if backwards:
                packages[key] = {"action": "hold", "reasons": [backwards], "n": prev.get("n", 0),
                                 "expected": list(prev.get("assets", {})), "entry": prev}
                continue
        if prev is None:
            reasons = ["new package"]
        else:
            reasons = [] if fingerprint(d) == prev.get("fingerprint") else _reasons(prev, d)
            if key in forced:
                reasons.append("forced")
        if not reasons:
            packages[key] = {"action": "keep", "reasons": [], "n": prev.get("n", 0),
                             "expected": list(prev.get("assets", {})), "entry": prev}
            continue
        n = _next_n(prev, d, published)
        e = entry(d, n)
        e["reasons"] = reasons
        packages[key] = {"action": "build", "reasons": reasons, "n": n,
                         "expected": expected_names(d, n), "entry": e}
    return {"packages": packages, "previous": manifest}


def matrix(p):
    rows = [{"package": key, "release_n": v["n"], "expected": v["expected"]}
            for key, v in sorted(p["packages"].items()) if v["action"] == "build"]
    return {"include": rows}


# --- command line -----------------------------------------------------------

def _lines(path):
    if not path or not Path(path).exists():
        return []
    return [line.strip() for line in Path(path).read_text().splitlines() if line.strip()]


def _load_manifest(path):
    if not path or not Path(path).exists() or not Path(path).read_text().strip():
        return None
    return json.loads(Path(path).read_text())


def cmd_plan(args):
    describes = {}
    for tsv in sorted(Path(args.describe_dir).glob("*.tsv")):
        try:
            describes[tsv.stem] = parse_describe(tsv.read_text())
        except ValueError as err:
            sys.exit(f"{tsv.stem}: {err}")
    if not describes:
        sys.exit("no descriptions to plan from")
    p = plan(_load_manifest(args.manifest), describes, _lines(args.published),
             set(_lines(args.force)), set(_lines(args.broken)))
    Path(args.out).write_text(json.dumps(p, indent=1, sort_keys=True) + "\n")
    Path(args.matrix).write_text(json.dumps(matrix(p)) + "\n")
    for key, v in sorted(p["packages"].items()):
        detail = f" at {v['n']}: " + "; ".join(v["reasons"]) if v["action"] == "build" else (
            ": " + "; ".join(v["reasons"]) if v["reasons"] else "")
        print(f"{v['action']:5} {key}{detail}")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="command", required=True)
    p = sub.add_parser("plan")
    p.add_argument("--manifest")
    p.add_argument("--published", required=True)
    p.add_argument("--describe-dir", required=True)
    p.add_argument("--force")
    p.add_argument("--broken")
    p.add_argument("--out", required=True)
    p.add_argument("--matrix", required=True)
    p.set_defaults(func=cmd_plan)
    args = ap.parse_args(argv)
    args.func(args)


if __name__ == "__main__":
    main()
