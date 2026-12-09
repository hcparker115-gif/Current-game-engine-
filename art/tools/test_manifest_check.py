# SPDX-License-Identifier: MIT
"""Tests for manifest_check.py: one valid material record, then one planted mistake per test.

    python3 -m unittest art/tools/test_manifest_check.py
"""
import copy, hashlib, json, os, struct, sys, tempfile, unittest, zlib

sys.path.insert(0, os.path.dirname(__file__))
import manifest_check as mc


def png(path, w, h, depth=8):
    """A minimal grayscale PNG of the given size and bit depth."""
    row = b"\x00" + b"\x00" * (w * depth // 8)
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, depth, 0, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(row * h)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    return hashlib.sha256(data).hexdigest()


class ManifestCheck(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        d = "art/mat"
        os.makedirs(os.path.join(self.root, d))
        with open(os.path.join(self.root, d, "recipe.json"), "w") as f:
            f.write("{}")
        recipe_sha = hashlib.sha256(b"{}").hexdigest()
        os.makedirs(os.path.join(self.root, "art", "styles"))
        with open(os.path.join(self.root, "art", "styles", "neutral-calibration.json"), "w") as f:
            json.dump({"id": "neutral-calibration", "version": "0.1.0"}, f)
        self.profile_sha = mc.sha256_file(os.path.join(self.root, "art", "styles", "neutral-calibration.json"))
        maps = []
        for role, cs, depth in (("base_color", "srgb", 8), ("normal", "linear", 8), ("roughness", "linear", 8), ("height", "linear", 16)):
            sha = png(os.path.join(self.root, d, role + ".png"), 64, 64, depth)
            maps.append({"role": role, "uri": "%s/%s.png" % (d, role), "color_space": cs, "sha256": sha,
                         "size_px": [64, 64], "bit_depth": depth})
        self.m = {
            "schema_version": "0.3", "id": "TC-MAT-000001", "version": "0.1.0", "status": "proposed",
            "category": "material", "tags": ["test"], "style": {"id": "neutral-calibration", "version": "0.1.0"},
            "source": {"uri": d + "/recipe.json", "sha256": recipe_sha, "recipe_uri": d + "/recipe.json",
                       "recipe_sha256": recipe_sha, "license": "MIT", "provenance": "test"},
            "dependencies": [], "variants": [],
            "physical": {"dimensions_m": [0.5, 0.5], "texels_per_meter": 128, "height_amplitude_mm": 0.1,
                         "normal_convention": "OpenGL", "maps": maps},
            "tests": [{"id": i, "state": "pending"} for i in mc.REQUIRED_TESTS["material"]],
            "validation": {"state": "pending", "report_uri": None}, "approval": None,
        }

    def tearDown(self):
        self.tmp.cleanup()

    def run_check(self, *records, history=None):
        paths = []
        for i, r in enumerate(records):
            p = os.path.join(self.root, "art", "rec%d" % i, "manifest.json")
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "w") as f:
                json.dump(r, f)
            paths.append(p)
            snaps = history if history is not None else ([r] if r.get("status") == "approved" else [])
            if i == 0 and snaps:
                os.makedirs(os.path.join(os.path.dirname(p), "history"), exist_ok=True)
                for s in snaps:
                    with open(os.path.join(os.path.dirname(p), "history", "%s.json" % s["version"]), "w") as f:
                        json.dump(s, f)
        rep, _ = mc.check(paths, root=self.root)
        return [msg for level, _, msg in rep.items if level == "FAIL"]

    def assertFails(self, record_or_records, text):
        recs = record_or_records if isinstance(record_or_records, list) else [record_or_records]
        fails = self.run_check(*recs)
        self.assertTrue(any(text in f for f in fails), "expected a failure containing %r, got %r" % (text, fails))

    def test_valid_record_passes(self):
        self.assertEqual(self.run_check(self.m), [])

    def test_calibration_manifest_passes(self):
        rep, _ = mc.check([os.path.join(mc.ROOT, "art", "calibration", "manifest.json")])
        self.assertFalse(rep.failed, rep.items)

    def test_schema_category_must_match_prefix(self):
        self.m["category"] = "mesh"
        self.assertFails(self.m, "schema")

    def test_material_needs_physical_maps(self):
        self.m["physical"] = None
        self.assertFails(self.m, "schema")

    def test_duplicate_id(self):
        self.assertFails([self.m, copy.deepcopy(self.m)], "is also used by")

    def test_hash_mismatch(self):
        self.m["physical"]["maps"][0]["sha256"] = "0" * 64
        self.assertFails(self.m, "does not match its sha256")

    def test_missing_file(self):
        self.m["physical"]["maps"][1]["uri"] = "art/mat/nope.png"
        self.assertFails(self.m, "does not exist")

    def test_role_twice(self):
        self.m["physical"]["maps"].append(copy.deepcopy(self.m["physical"]["maps"][0]))
        self.assertFails(self.m, "appears twice")

    def test_role_per_condition(self):
        for mp in copy.deepcopy(self.m["physical"]["maps"]):
            mp["condition"] = "weathered"
            self.m["physical"]["maps"].append(mp)
        weathered = self.m["physical"]["maps"][-1]
        self.assertEqual(self.run_check(self.m), [])
        self.m["physical"]["maps"].append(copy.deepcopy(weathered))
        self.assertFails(self.m, "appears twice")

    def test_colour_space_by_role(self):
        self.m["physical"]["maps"][2]["color_space"] = "srgb"
        self.assertFails(self.m, "the convention is linear")

    def test_png_size_and_depth(self):
        self.m["physical"]["maps"][0]["size_px"] = [128, 128]
        self.m["physical"]["maps"][3]["bit_depth"] = 8
        fails = self.run_check(self.m)
        self.assertTrue(any("is 64x64" in f for f in fails), fails)
        self.assertTrue(any("is 16-bit" in f for f in fails), fails)

    def test_texel_density(self):
        self.m["physical"]["texels_per_meter"] = 256
        self.assertFails(self.m, "texels per metre")

    def test_directx_normals(self):
        self.m["physical"]["normal_convention"] = "DirectX"
        self.assertFails(self.m, "must be OpenGL")

    def test_orm_must_be_derived(self):
        sha = png(os.path.join(self.root, "art/mat/orm.png"), 64, 64)
        self.m["physical"]["maps"].append({"role": "orm", "uri": "art/mat/orm.png", "color_space": "linear", "sha256": sha})
        self.assertFails(self.m, "must be marked derived")

    def test_not_applicable_needs_reason(self):
        self.m["tests"][2] = {"id": "board-render-gpu", "state": "not_applicable"}
        self.assertFails(self.m, "without a reason")

    def test_pass_with_pending_tests(self):
        self.m["validation"] = {"state": "pass", "report_uri": None}
        self.assertFails(self.m, "tests are pending")

    def test_dependency_resolution(self):
        other = copy.deepcopy(self.m)
        other["id"] = "TC-MAT-000002"
        other["dependencies"] = [{"id": "TC-MAT-000001", "version": "0.1.0", "sha256": mc.output_digest(self.m)}]
        self.assertEqual(self.run_check(self.m, other), [])
        other["dependencies"][0]["version"] = "0.2.0"
        self.assertFails([self.m, other], "is version 0.1.0")
        other["dependencies"] = [{"id": "TC-MAT-000001", "version": "0.1.0", "sha256": "1" * 64}]
        self.assertFails([self.m, other], "changed")
        other["dependencies"] = [{"id": "TC-MAT-000009", "version": "0.1.0", "sha256": None}]
        self.assertFails([self.m, other], "not in the registry")

    def test_dependency_cycle(self):
        a, b = self.m, copy.deepcopy(self.m)
        b["id"] = "TC-MAT-000002"
        a["dependencies"] = [{"id": "TC-MAT-000002", "version": "0.1.0", "sha256": None}]
        b["dependencies"] = [{"id": "TC-MAT-000001", "version": "0.1.0", "sha256": None}]
        self.assertFails([a, b], "dependency cycle")

    def _approve(self):
        self.m["status"] = "approved"
        self.m["style"]["sha256"] = self.profile_sha
        self.m["tests"] = [{"id": i, "state": "pass"} for i in mc.REQUIRED_TESTS["material"]]
        self.m["validation"] = {"state": "pass", "report_uri": "art/mat/recipe.json"}
        self.m["approval"] = {"owner": "Elf", "reference": "test", "date": "2026-12-08",
                              "output_sha256": mc.output_digest(self.m), "profile_sha256": self.profile_sha}

    def test_approved_binds_output_digest(self):
        self._approve()
        self.assertEqual(self.run_check(self.m), [])
        # change an output after approval: the record no longer matches what was approved
        path = os.path.join(self.root, "art/mat/roughness.png")
        self.m["physical"]["maps"][2]["sha256"] = png(path, 64, 64)  # same content, so digest unchanged
        self.assertEqual(self.run_check(self.m), [])
        self.m["physical"]["maps"][2]["sha256"] = png(path, 32, 64)
        self.m["physical"]["maps"][2].pop("size_px")
        self.assertFails(self.m, "outputs changed after approval")

    def test_approved_requires_hashes(self):
        self._approve()
        self.m["physical"]["maps"][0]["sha256"] = None
        self.m["approval"]["output_sha256"] = mc.output_digest(self.m)
        self.assertFails(self.m, "schema")

    def test_approved_depends_on_unapproved(self):
        dep = copy.deepcopy(self.m)
        dep["id"] = "TC-MAT-000002"
        self.m["dependencies"] = [{"id": "TC-MAT-000002", "version": "0.1.0", "sha256": mc.output_digest(dep)}]
        self._approve()
        self.assertFails([self.m, dep], "which is proposed")


    def test_path_escape(self):
        self.m["physical"]["maps"][0]["uri"] = "art/../../etc/passwd"
        self.assertFails(self.m, "escapes the repository")
        self.m["physical"]["maps"][0]["uri"] = "/etc/passwd"
        self.assertFails(self.m, "escapes the repository")

    def test_required_tests(self):
        self.m["tests"] = [t for t in self.m["tests"] if t["id"] != "owner-review"]
        self.assertFails(self.m, "required test owner-review")

    def test_required_map_roles_per_condition(self):
        self.m["physical"]["maps"] = [mp for mp in self.m["physical"]["maps"] if mp["role"] != "normal"]
        self.assertFails(self.m, "has no normal map")

    def test_profile_pinned(self):
        self.m["style"]["sha256"] = "b" * 64
        self.assertFails(self.m, "style profile")
        self.m["style"] = {"id": "neutral-calibration", "version": "0.2.0", "sha256": None}
        self.assertFails(self.m, "is version 0.1.0")

    def test_approved_needs_snapshot(self):
        self._approve()
        fails = self.run_check(self.m, history=[])
        self.assertTrue(any("history/0.1.0.json" in f for f in fails), fails)

    def test_history_is_immutable(self):
        self._approve()
        approved = copy.deepcopy(self.m)
        # a new version may move on...
        nxt = copy.deepcopy(self.m)
        nxt.update(version="0.2.0", status="proposed", approval=None, validation={"state": "pending", "report_uri": None})
        self.assertEqual(self.run_check(nxt, history=[approved]), [])
        # ...but may not go back, and the approved version's files may not change
        old = copy.deepcopy(nxt)
        old["version"] = "0.0.9"
        self.assertTrue(any("older than approved" in f for f in self.run_check(old, history=[approved])))
        png(os.path.join(self.root, "art/mat/base_color.png"), 32, 64)
        self.assertTrue(any("approved outputs are immutable" in f for f in self.run_check(nxt, history=[approved])))
        # and an approved version cannot be edited in place
        self.assertTrue(any("change the version" in f for f in self.run_check(nxt | {"version": "0.1.0"}, history=[approved])))

    def test_provisional_id_only_while_proposed(self):
        # an outside submission's own ID passes while proposed (with a warning), never once approved
        self.assertEqual(self.run_check(self.m | {"id": "GPT-COURTYARD-001"}), [])
        self.assertFails(self.m | {"id": "GPT-COURTYARD-001", "status": "deprecated"}, "provisional id")
        self.assertFails(self.m | {"id": "not an id"}, "schema:")

    def test_non_record_manifest_is_skipped(self):
        # an artist's own manifest.json (no schema_version) is not a record: a warning, never a crash
        self.assertEqual(self.run_check({"status": "proposed", "source": "scene.blend", "assets": []}), [])


if __name__ == "__main__":
    unittest.main()
