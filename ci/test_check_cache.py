import json
from pathlib import Path
import tempfile
import unittest

from check_cache import expected, spawns, verify


def results(mode="reuse", mac=False):
    return [
        dict(targetLabel=target, mnemonic=action, runner="remote cache hit", cacheHit=True)
        for target, action in expected(mode, mac)
    ]


class CacheTest(unittest.TestCase):
    def test_real_log_framing(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "log"
            path.write_text("\n".join(json.dumps(item, indent=2) for item in results()))
            self.assertEqual(verify(spawns(path), "reuse", False), 10)

    def test_missing_bundle_or_apple_actions(self):
        with self.assertRaisesRegex(ValueError, "JuceBundle"):
            verify([s for s in results() if s["mnemonic"] != "JuceBundle"], "reuse", False)
        with self.assertRaisesRegex(ValueError, "Gain_au"):
            verify(results(), "reuse", True)
        self.assertEqual(verify(results(mac=True), "reuse", True), 17)

    def test_local_hit_or_partial_recompile_is_not_remote_reuse(self):
        for runner, hit in [("disk cache hit", True), ("linux-sandbox", False)]:
            actions = results()
            actions.append(dict(actions[0], runner=runner, cacheHit=hit))
            with self.assertRaisesRegex(ValueError, "Gain_processor"):
                verify(actions, "reuse", False)

    def test_change_requires_both_misses(self):
        actions = results("change")
        actions[0].update(runner="darwin-sandbox", cacheHit=False)
        with self.assertRaisesRegex(ValueError, "CppLink"):
            verify(actions, "change", True)
        actions[1].update(runner="darwin-sandbox", cacheHit=False)
        self.assertEqual(verify(actions, "change", True), 2)
        with self.assertRaisesRegex(ValueError, "missing"):
            verify([], "change", False)
