"""Unit tests for resolve.py: python3 -m unittest discover -s .github/scripts"""

import unittest

import resolve as r

DIST = ".fc45"


def describe(rpms=(), republish=None, source=("git:x@1",), links=None, recipe="r1", helpers=1):
    lines = [f"recipe\t{recipe}", f"helpers\t{helpers}", f"dist\t{DIST}"]
    lines += [f"rpm\t{n}\t{v}\t{a}\t{i}" for n, v, a, i in rpms]
    lines += [f"republish\t{f}\t{p}" for f, p in (republish or {}).items()]
    lines += [f"source\t{s}" for s in source]
    lines += [f"link\t{n}\t{v}" for n, v in (links or {}).items()]
    return r.parse_describe("\n".join(lines) + "\n")


QT = dict(rpms=[("qtengine", "0.2.4", "x86_64", "")], links={"qt6-qtbase-devel": "6.11.2"})


def entry_for(d, n, assets=None):
    """The manifest entry a previous run would have written for d at n."""
    names = r.expected_names(d, n)
    e = r.entry(d, n)
    e["assets"] = assets or {name: name for name in names}
    e["reasons"] = []
    e["closure_ok"] = True
    return e


def plan_one(d, manifest_entry=None, published=(), forced=(), broken=(), manifest=True):
    m = {"version": 1, "packages": {"pkg": manifest_entry}} if manifest_entry else None
    if manifest and m is None:
        m = {"version": 1, "packages": {}}
    return r.plan(m, {"pkg": d}, list(published), set(forced), set(broken))["packages"]["pkg"]


class Versions(unittest.TestCase):
    def test_rpmvercmp(self):
        self.assertEqual(r.rpmvercmp("6.12.1", "6.11.2"), 1)
        self.assertEqual(r.rpmvercmp("1.0~rc1", "1.0"), -1)
        self.assertEqual(r.rpmvercmp("1.0^git1", "1.0"), 1)
        self.assertEqual(r.rpmvercmp("0.2.4", "0.2.4"), 0)
        self.assertEqual(r.rpmvercmp("1.10", "1.9"), 1)
        self.assertEqual(r.rpmvercmp("1.0a", "1.0"), 1)

    def test_release(self):
        self.assertEqual(r.release(3, ""), "3.mink")
        self.assertEqual(r.release(1, "20261216git31e0a30"), "1.20261216git31e0a30.mink")

    def test_expected_names_sanitized(self):
        d = describe(rpms=[("foo", "1:2.0^git1", "x86_64", "")], republish={"bar-1-1.fc45.noarch.rpm": "p"})
        self.assertEqual(r.expected_names(d, 2), ["foo-2.0-git1-2.mink.fc45.x86_64.rpm", "bar-1-1.fc45.noarch.rpm"])


class Plan(unittest.TestCase):
    def test_new_package_builds_at_1(self):
        p = plan_one(describe(**QT), manifest=False)
        self.assertEqual((p["action"], p["n"], p["reasons"]), ("build", 1, ["new package"]))
        self.assertEqual(p["expected"], ["qtengine-0.2.4-1.mink.fc45.x86_64.rpm"])

    def test_unchanged_keeps(self):
        d = describe(**QT)
        prev = entry_for(d, 2)
        p = plan_one(d, prev)
        self.assertEqual(p["action"], "keep")
        self.assertEqual(p["expected"], list(prev["assets"]))
        self.assertEqual(p["entry"], prev)

    def test_library_moved(self):
        prev = entry_for(describe(**QT), 2)
        p = plan_one(describe(rpms=QT["rpms"], links={"qt6-qtbase-devel": "6.12.1"}), prev)
        self.assertEqual((p["action"], p["n"]), ("build", 3))
        self.assertEqual(p["reasons"], ["library moved: qt6-qtbase-devel 6.11.2 → 6.12.1"])

    def test_new_version_resets_n(self):
        prev = entry_for(describe(**QT), 4)
        p = plan_one(describe(rpms=[("qtengine", "0.2.5", "x86_64", "")], links=QT["links"]), prev)
        self.assertEqual((p["action"], p["n"]), ("build", 1))
        self.assertEqual(p["reasons"], ["new upstream version: qtengine 0.2.4 → 0.2.5"])

    def test_upstream_bytes_changed(self):
        f = "docker-ce-29.1.0-1.fc45.x86_64.rpm"
        prev = entry_for(describe(republish={f: "aaa"}), 0)
        p = plan_one(describe(republish={f: "bbb"}), prev)
        self.assertEqual((p["action"], p["reasons"]), ("build", [f"upstream bytes changed: {f}"]))
        self.assertEqual(p["expected"], [f])

    def test_recipe_changed(self):
        prev = entry_for(describe(**QT), 1)
        p = plan_one(describe(**QT, recipe="r2"), prev)
        self.assertEqual((p["action"], p["n"], p["reasons"]), ("build", 2, ["recipe changed"]))

    def test_source_changed(self):
        prev = entry_for(describe(**QT, source=("anarchy:den=aaa",)), 1)
        p = plan_one(describe(**QT, source=("anarchy:den=bbb",)), prev)
        self.assertEqual(p["reasons"], ["pin moved"])
        prev = entry_for(describe(**QT, source=("tarball:u@sha256:1",)), 1)
        p = plan_one(describe(**QT, source=("tarball:u@sha256:2",)), prev)
        self.assertEqual(p["reasons"], ["source changed"])

    def test_forced(self):
        d = describe(**QT)
        p = plan_one(d, entry_for(d, 1), forced={"pkg"})
        self.assertEqual((p["action"], p["n"], p["reasons"]), ("build", 2, ["forced"]))

    def test_migration_n_from_published(self):
        p = plan_one(describe(**QT), manifest=False, published=["qtengine-0.2.4-2.mink.fc45.x86_64.rpm"])
        self.assertEqual(p["n"], 3)

    def test_stale_manifest_floor(self):
        prev = entry_for(describe(**QT), 3)
        published = ["qtengine-0.2.4-4.mink.fc45.x86_64.1a2b3c4d.rpm"]
        p = plan_one(describe(rpms=QT["rpms"], links={"qt6-qtbase-devel": "6.12.1"}), prev, published)
        self.assertEqual(p["n"], 5)

    def test_floor_ignores_longer_names(self):
        p = plan_one(describe(**QT), manifest=False, published=["qtengine-qt5-0.2.4-9.mink.fc45.x86_64.rpm"])
        self.assertEqual(p["n"], 1)

    def test_version_backwards_holds(self):
        prev = entry_for(describe(rpms=[("try", "1.10.1", "noarch", "")]), 2)
        p = plan_one(describe(rpms=[("try", "1.10.0", "noarch", "")]), prev)
        self.assertEqual(p["action"], "hold")
        self.assertEqual(p["reasons"], ["upstream version went backwards: try 1.10.1 → 1.10.0"])
        self.assertEqual(p["entry"], prev)
        self.assertEqual(p["expected"], list(prev["assets"]))

    def test_republish_only_has_no_n(self):
        p = plan_one(describe(republish={"a-1-1.fc45.noarch.rpm": "x"}), manifest=False)
        self.assertEqual(p["n"], 0)

    def test_matrix_lists_builds(self):
        d = describe(**QT)
        m = {"version": 1, "packages": {"kept": entry_for(d, 1)}}
        out = r.plan(m, {"kept": d, "new": describe(rpms=[("try", "1", "noarch", "")])}, [], set(), set())
        self.assertEqual(r.matrix(out), {"include": [
            {"package": "new", "release_n": 1, "expected": ["try-1-1.mink.fc45.noarch.rpm"]}]})


class Finalize(unittest.TestCase):
    def plan_for(self, describes, manifest=None):
        return r.plan(manifest, describes, [], set(), set())

    def test_asset_name(self):
        self.assertEqual(r.asset_name("foo-1.0~rc1-1.mink.fc45.x86_64.rpm", "1a2b3c4d99"),
                         "foo-1.0.rc1-1.mink.fc45.x86_64.1a2b3c4d.rpm")
        self.assertEqual(r.asset_name("libnccl-2.32.7-1+cuda13.5.x86_64.rpm", "1a2b3c4d99"),
                         "libnccl-2.32.7-1.cuda13.5.x86_64.1a2b3c4d.rpm")

    def test_finalize_build(self):
        d = describe(**QT)
        p = self.plan_for({"qt": d})
        name = "qtengine-0.2.4-1.mink.fc45.x86_64.rpm"
        m, failed = r.finalize(p, {name: "ab" * 32})
        e = m["packages"]["qt"]
        self.assertEqual(failed, [])
        self.assertEqual((e["fingerprint"], e["n"]), (r.fingerprint(d), 1))
        self.assertEqual(e["assets"], {name: "qtengine-0.2.4-1.mink.fc45.x86_64.abababab.rpm"})
        self.assertEqual(e["reasons"], ["new package"])

    def test_finalize_failed_build_keeps_previous(self):
        old = describe(**QT)
        prev = entry_for(old, 2)
        manifest = {"version": 1, "packages": {"qt": prev}}
        p = self.plan_for({"qt": describe(rpms=QT["rpms"], links={"qt6-qtbase-devel": "6.12.1"})}, manifest)
        m, failed = r.finalize(p, {})
        self.assertEqual(failed, ["qt"])
        self.assertEqual(m["packages"]["qt"], prev)

    def test_finalize_new_package_failed_dropped(self):
        m, failed = r.finalize(self.plan_for({"qt": describe(**QT)}), {})
        self.assertEqual((failed, m["packages"]), (["qt"], {}))

    def test_finalize_keep_and_hold_copy_previous(self):
        kept, held = describe(**QT), describe(rpms=[("try", "1.10.1", "noarch", "")])
        manifest = {"version": 1, "packages": {"kept": entry_for(kept, 1), "held": entry_for(held, 2)}}
        p = self.plan_for({"kept": kept, "held": describe(rpms=[("try", "1.10.0", "noarch", "")])}, manifest)
        m, failed = r.finalize(p, {})
        self.assertEqual((failed, m["packages"]), ([], manifest["packages"]))

    def test_broken_rebuilds_once(self):
        d = describe(**QT)
        fine = entry_for(d, 2)
        self.assertEqual(plan_one(d, fine, broken={"qtengine"})["reasons"], ["no longer installs"])
        self.assertEqual(plan_one(d, fine, broken={"qtengine"})["action"], "build")
        flagged = dict(fine, closure_ok=False)
        self.assertEqual(plan_one(d, flagged, broken={"qtengine"})["action"], "keep")

    def gate_case(self, before, after, previous=True):
        d_old, d_new = describe(**QT), describe(rpms=QT["rpms"], links={"qt6-qtbase-devel": "6.12.1"})
        prev = {"version": 1, "packages": {"qt": entry_for(d_old, 2)}} if previous else None
        cand_entry = entry_for(d_new, 3)
        cand = {"version": 1, "packages": {"qt": cand_entry}}
        return r.gate(cand, prev, set(before), set(after)), prev, cand_entry

    def test_gate_reverts_regression(self):
        (m, reverted), prev, cand = self.gate_case(before=(), after={"qtengine"})
        self.assertEqual(reverted, ["qt"])
        self.assertEqual(m["packages"]["qt"], dict(prev["packages"]["qt"], closure_ok=True,
                                                   rejected=cand["fingerprint"]))

    def test_gate_keeps_when_old_also_broken(self):
        (m, reverted), _, cand = self.gate_case(before={"qtengine"}, after={"qtengine"})
        self.assertEqual(reverted, [])
        self.assertEqual(m["packages"]["qt"], dict(cand, closure_ok=False))

    def test_gate_new_package_broken_kept_flagged(self):
        (m, reverted), _, cand = self.gate_case(before=(), after={"qtengine"}, previous=False)
        self.assertEqual(reverted, [])
        self.assertEqual(m["packages"]["qt"], dict(cand, closure_ok=False))

    def test_gate_revert_is_not_retried(self):
        # A build the gate put back is not built again from the same inputs
        # every run; a change in them, or forcing it, builds again.
        (m, reverted), prev, cand = self.gate_case(before=(), after={"qtengine"})
        d_new = describe(rpms=QT["rpms"], links={"qt6-qtbase-devel": "6.12.1"})
        again = plan_one(d_new, m["packages"]["qt"])
        self.assertEqual(again["action"], "hold")
        self.assertIn("its last build did not install", again["reasons"])
        self.assertEqual(plan_one(d_new, m["packages"]["qt"], forced={"pkg"})["action"], "build")
        newer = describe(rpms=QT["rpms"], links={"qt6-qtbase-devel": "6.12.2"})
        self.assertEqual(plan_one(newer, m["packages"]["qt"])["action"], "build")

    def test_gate_leaves_entries_not_built_this_run(self):
        # Kept packages that stop installing keep closure_ok, so the next
        # plan still rebuilds them once.
        d = describe(**QT)
        e = entry_for(d, 2)
        cand = {"version": 1, "packages": {"qt": e}}
        m, reverted = r.gate(cand, {"version": 1, "packages": {"qt": e}}, set(), {"qtengine"})
        self.assertEqual((reverted, m["packages"]["qt"]), ([], e))
        self.assertEqual(plan_one(d, m["packages"]["qt"], broken={"qtengine"})["action"], "build")

    def test_gate_marks_installable_packages(self):
        (m, reverted), _, cand = self.gate_case(before={"qtengine"}, after=())
        self.assertEqual((reverted, m["packages"]["qt"]["closure_ok"]), ([], True))

    def test_summary_rows(self):
        qt_old, qt_new = describe(**QT), describe(rpms=QT["rpms"], links={"qt6-qtbase-devel": "6.12.1"})
        try_old = describe(rpms=[("try", "1.10.1", "noarch", "")])
        try_new = describe(rpms=[("try", "1.10.0", "noarch", "")])
        manifest = {"version": 1, "packages": {"qtengine": entry_for(qt_old, 2), "try": entry_for(try_old, 1)}}
        p = r.plan(manifest, {"qtengine": qt_new, "try": try_new}, [], set(), set())
        rows = [line for line in r.summary(p).splitlines() if line.startswith("| ") and "---" not in line][1:]
        self.assertEqual(len(rows), 2)
        self.assertIn("qtengine", rows[0])
        self.assertIn("0.2.4-2 → 0.2.4-3", rows[0])
        self.assertIn("library moved: qt6-qtbase-devel 6.11.2 → 6.12.1", rows[0])
        self.assertIn("try", rows[1])

    def test_summary_nothing(self):
        d = describe(**QT)
        p = r.plan({"version": 1, "packages": {"qt": entry_for(d, 1)}}, {"qt": d}, [], set(), set())
        self.assertEqual(r.summary(p), "Nothing to rebuild.")

    def test_prune_list(self):
        from datetime import datetime, timezone
        manifest = {"version": 1, "packages": {"qt": {
            "rpms": [["a", "1", "noarch", ""]], "republish": {},
            "assets": {"a-1-3.mink.fc45.noarch.rpm": "a-1-3.mink.fc45.noarch.11111111.rpm"}}}}
        assets = [
            {"name": "a-1-3.mink.fc45.noarch.11111111.rpm", "created_at": "2026-12-01T00:00:00Z"},
            {"name": "a-1-2.mink.fc45.noarch.22222222.rpm", "created_at": "2026-12-14T00:00:00Z"},
            {"name": "a-1-4.mink.fc45.noarch.33333333.rpm", "created_at": "2026-12-15T22:00:00Z"},
        ]
        now = datetime(2026, 12, 16, 0, 0, tzinfo=timezone.utc)
        self.assertEqual(r.prune_list(manifest, assets, now), ["a-1-2.mink.fc45.noarch.22222222.rpm"])

    def test_prune_waits_a_run_after_the_last_reference(self):
        # The live repodata named a-1-2 until this run: a client that fetched
        # it just before may still download that file.
        from datetime import datetime, timezone
        entry = {"rpms": [["a", "1", "noarch", ""]], "republish": {}}
        manifest = {"version": 1, "packages": {"a": dict(entry, assets={"a-1-3.mink.fc45.noarch.rpm": "a-1-3.x.rpm"})}}
        previous = {"version": 1, "packages": {"a": dict(entry, assets={"a-1-2.mink.fc45.noarch.rpm": "a-1-2.mink.fc45.noarch.rpm"})}}
        assets = [{"name": "a-1-2.mink.fc45.noarch.rpm", "created_at": "2026-12-01T00:00:00Z"},
                  {"name": "a-1-1.mink.fc45.noarch.rpm", "created_at": "2026-12-01T00:00:00Z"}]
        now = datetime(2026, 12, 16, 0, 0, tzinfo=timezone.utc)
        self.assertEqual(r.prune_list(manifest, assets, now, previous), ["a-1-1.mink.fc45.noarch.rpm"])

    def test_prune_keeps_packages_the_manifest_lacks(self):
        # den failed its first build after the move to manifests: it has no
        # entry, and its published file is the only copy in the repo.
        from datetime import datetime, timezone
        manifest = {"version": 1, "packages": {"qt": {
            "rpms": [["qtengine", "0.2.4", "x86_64", ""]], "republish": {},
            "assets": {"qtengine-0.2.4-3.mink.fc45.x86_64.rpm": "qtengine-0.2.4-3.mink.fc45.x86_64.abababab.rpm"}}}}
        assets = [
            {"name": "qtengine-0.2.4-2.mink.fc45.x86_64.rpm", "created_at": "2026-12-01T00:00:00Z"},
            {"name": "den-1.7.0-1.20261215git31e0a30.mink.fc45.x86_64.rpm", "created_at": "2026-12-01T00:00:00Z"},
        ]
        now = datetime(2026, 12, 16, 0, 0, tzinfo=timezone.utc)
        self.assertEqual(r.prune_list(manifest, assets, now), ["qtengine-0.2.4-2.mink.fc45.x86_64.rpm"])


if __name__ == "__main__":
    unittest.main()
