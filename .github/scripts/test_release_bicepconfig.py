# ------------------------------------------------------------
# Copyright 2026 The Radius Authors.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# ------------------------------------------------------------

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT_DIR = Path(__file__).resolve().parent
FILTER = SCRIPT_DIR / "release-bicepconfig.awk"
RELEASE_REWRITE = SCRIPT_DIR / "release-bicepconfig.sh"
FIXTURES = SCRIPT_DIR / "testdata"


class ReleaseBicepConfigTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = (FIXTURES / "release-bicepconfig.input.json").read_text()
        cls.expected = (FIXTURES / "release-bicepconfig.expected.json").read_text()

    def rewrite(self, source, channel="1.2"):
        result = subprocess.run(
            ["awk", "-v", f"CHANNEL={channel}", "-f", str(FILTER)],
            input=source,
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        return result.stdout

    def test_pins_both_edge_extensions_and_preserves_other_properties(self):
        self.assertEqual(self.rewrite(self.source), self.expected)

    def test_compact_json(self):
        source = json.dumps(json.loads(self.source), separators=(",", ":"))
        expected = json.dumps(json.loads(self.expected), separators=(",", ":")) + "\n"
        self.assertEqual(self.rewrite(source), expected)

    def test_preserves_stable_references(self):
        for suffix in (
            ":latest",
            ":0.60",
            ":0.60.2",
            ":0.60.0-rc.1",
            "@sha256:" + "a" * 64,
        ):
            with self.subTest(suffix=suffix):
                source = json.dumps({
                    "extensions": {
                        alias: f"br:ghcr.io/radius-project/bicep-types-{alias}{suffix}"
                        for alias in ("radius", "aws")
                    }
                }) + "\n"
                self.assertEqual(self.rewrite(source), source)

    def test_preserves_near_matches(self):
        for alias in ("radius", "aws"):
            for reference in (
                f"br:ghcr.io/example/bicep-types-{alias}:edge",
                f"br:ghcr.io/radius-project/custom-bicep-types-{alias}:edge",
                f"br:ghcr.io/radius-project/bicep-types-{alias}:edge-preview",
                f"prefix br:ghcr.io/radius-project/bicep-types-{alias}:edge",
            ):
                with self.subTest(reference=reference):
                    source = json.dumps({"extensions": {alias: reference}}) + "\n"
                    self.assertEqual(self.rewrite(source), source)

    def test_rewrite_is_idempotent(self):
        self.assertEqual(self.rewrite(self.expected), self.expected)

    def test_channel_is_not_hardcoded(self):
        expected = json.loads(self.expected)
        for alias in ("radius", "aws"):
            expected["extensions"][alias] = (
                f"br:ghcr.io/radius-project/bicep-types-{alias}:10.20"
            )
        self.assertEqual(json.loads(self.rewrite(self.source, "10.20")), expected)

    def test_release_version_selection_and_rewrite(self):
        for version, tag in (
            ("0.62.0", "0.62"),
            ("0.62.7", "0.62"),
            ("0.62.0+build-1", "0.62"),
            ("0.62.0-rc.6", "0.62.0-rc.6"),
            ("0.62.0-rc6", "0.62.0-rc6"),
            ("0.1.0-rc1", "0.1.0-rc1"),
        ):
            with self.subTest(version=version):
                result = subprocess.run(
                    ["bash", str(RELEASE_REWRITE), version, "-"],
                    input=self.source,
                    text=True,
                    capture_output=True,
                    check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                expected = self.source
                for alias in ("radius", "aws"):
                    expected = expected.replace(
                        f'"br:ghcr.io/radius-project/bicep-types-{alias}:edge"',
                        f'"br:ghcr.io/radius-project/bicep-types-{alias}:{tag}"',
                    )
                self.assertEqual(result.stdout, expected)

    def test_invalid_release_versions_fail_without_output(self):
        for version in (
            "",
            "0.62",
            "v0.62.0",
            "0.62.0-rc.06",
            "0.62.0-rc.6+build.1",
        ):
            with self.subTest(version=version):
                result = subprocess.run(
                    ["bash", str(RELEASE_REWRITE), version, "-"],
                    input=self.source,
                    text=True,
                    capture_output=True,
                    check=False,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertTrue(result.stderr.strip())
                self.assertEqual(result.stdout, "")

    def test_release_checkout_updates_root_and_nested_configs(self):
        for version, tag in (
            ("0.62.7", "0.62"),
            ("0.62.0-rc.6", "0.62.0-rc.6"),
            ("0.62.0-rc6", "0.62.0-rc6"),
        ):
            with self.subTest(version=version), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                rolling_paths = (
                    "bicepconfig.json",
                    "samples/aws/bicepconfig.json",
                    "samples/nested demo/child/bicepconfig.json",
                )
                tracked = {path: self.source for path in rolling_paths}
                tracked["samples/pinned/bicepconfig.json"] = json.dumps({
                    "experimentalFeaturesEnabled": {"ociEnabled": True},
                    "extensions": {
                        "radius": "br:biceptypes.azurecr.io/radius:0.62",
                        "aws": "br:ghcr.io/radius-project/bicep-types-aws:0.62",
                    },
                })
                tracked[".github/testdata/bicepconfig.json"] = self.source
                for path, content in tracked.items():
                    file = root / path
                    file.parent.mkdir(parents=True, exist_ok=True)
                    file.write_text(content)
                (root / "bicepconfig.json").chmod(0o640)
                modes = {path: (root / path).stat().st_mode for path in tracked}
                subprocess.run(["git", "init", "--quiet"], cwd=root, check=True)
                subprocess.run(["git", "add", "--", *tracked], cwd=root, check=True)
                untracked = root / "samples/untracked/bicepconfig.json"
                untracked.parent.mkdir()
                untracked.write_text(self.source)

                result = subprocess.run(
                    ["bash", str(RELEASE_REWRITE), version, "--all"],
                    cwd=root,
                    text=True,
                    capture_output=True,
                    check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                for path, content in tracked.items():
                    if path in rolling_paths:
                        for alias in ("radius", "aws"):
                            content = content.replace(
                                f'"br:ghcr.io/radius-project/bicep-types-{alias}:edge"',
                                f'"br:ghcr.io/radius-project/bicep-types-{alias}:{tag}"',
                            )
                    self.assertEqual((root / path).read_text(), content, path)
                    self.assertEqual((root / path).stat().st_mode, modes[path], path)
                self.assertEqual(untracked.read_text(), self.source)
                self.assertEqual(list(root.rglob("bicepconfig.json.*")), [])

    def test_release_checkout_missing_tracked_config_fails(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            config = root / "bicepconfig.json"
            config.write_text(self.source)
            subprocess.run(["git", "init", "--quiet"], cwd=root, check=True)
            subprocess.run(["git", "add", "--", config.name], cwd=root, check=True)
            config.unlink()
            result = subprocess.run(
                ["bash", str(RELEASE_REWRITE), "0.62.0", "--all"],
                cwd=root,
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertTrue(result.stderr.strip())
            self.assertFalse(config.exists())
            self.assertEqual(list(root.glob("bicepconfig.json.*")), [])

    def test_missing_channel_fails(self):
        result = subprocess.run(
            ["awk", "-f", str(FILTER)],
            input=self.source,
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Error: CHANNEL is not set.", result.stderr)
        self.assertEqual(result.stdout, "")

    def test_missing_input_file_fails(self):
        with tempfile.TemporaryDirectory() as directory:
            missing_file = Path(directory) / "bicepconfig.json"
            result = subprocess.run(
                ["awk", "-v", "CHANNEL=1.2", "-f", str(FILTER), str(missing_file)],
                text=True,
                capture_output=True,
                check=False,
            )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(str(missing_file), result.stderr)
        self.assertEqual(result.stdout, "")


class SampleExtensionPolicyTests(unittest.TestCase):
    sample = SCRIPT_DIR.parent.parent / "samples" / "local-aks-aci"

    def check_policy(self, root, shell, succeeds):
        sample = root / "samples" / "local-aks-aci"
        environment = {
            "PATH": os.environ["PATH"],
            "HOME": str(root),
            "DEMO_ROOT": str(sample),
            "DEMO_COMMON": str(self.sample / "scripts/Demo.Common.ps1"),
        }
        if shell == "bash":
            command = [
                "bash", "-c",
                'source "$1"; bicep_extension_matches_repository "$2"',
                "test", str(self.sample / "scripts/Recipe.Pins.sh"), str(sample),
            ]
        else:
            command = [
                "pwsh", "-NoLogo", "-NoProfile", "-NonInteractive", "-Command",
                ". $env:DEMO_COMMON; $script:DemoRoot = $env:DEMO_ROOT; "
                "Assert-DemoBicepExtensionPolicy",
            ]
        result = subprocess.run(
            command, cwd=root, env=environment, text=True, capture_output=True, check=False
        )
        if succeeds:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)

    def check_generated_policies(self, shell):
        development_config = (FIXTURES / "release-bicepconfig.input.json").read_bytes()
        for version, tag in (
            (None, "edge"),
            ("0.63.2", "0.63"),
            ("0.63.0-rc.1", "0.63.0-rc.1"),
            ("0.63.0-rc1", "0.63.0-rc1"),
        ):
            with self.subTest(shell=shell, version=version), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                sample = root / "samples" / "local-aks-aci"
                sample.mkdir(parents=True)
                root_config = root / "bicepconfig.json"
                root_config.write_bytes(development_config)
                config_path = sample / "bicepconfig.json"
                config_path.write_bytes(development_config)
                pins = {
                    name: (self.sample / name).read_bytes()
                    for name in ("radius-version.txt", "kubernetes-recipes.lock.json", "images.lock.json")
                }
                for name, content in pins.items():
                    (sample / name).write_bytes(content)
                subprocess.run(["git", "init", "--quiet"], cwd=root, check=True)
                subprocess.run(["git", "add", "--all"], cwd=root, check=True)
                if version:
                    subprocess.run(
                        ["bash", str(RELEASE_REWRITE), version, "--all"],
                        cwd=root, text=True, capture_output=True, check=True,
                    )
                config = json.loads(config_path.read_text())
                self.assertEqual(
                    config["extensions"]["radius"],
                    f"br:ghcr.io/radius-project/bicep-types-radius:{tag}",
                )
                self.check_policy(root, shell, True)
                for invalid_tag in ("0.62", "latest", "edge", "0.63"):
                    if invalid_tag == tag:
                        continue
                    with self.subTest(invalid_tag=invalid_tag):
                        config["extensions"]["radius"] = (
                            f"br:ghcr.io/radius-project/bicep-types-radius:{invalid_tag}"
                        )
                        config_path.write_text(json.dumps(config))
                        self.check_policy(root, shell, False)
                config["extensions"]["radius"] = (
                    f"br:ghcr.io/radius-project/bicep-types-radius:{tag}"
                )
                for invalid_flag in (False, "true"):
                    config["experimentalFeaturesEnabled"]["ociEnabled"] = invalid_flag
                    config_path.write_text(json.dumps(config))
                    self.check_policy(root, shell, False)
                config["experimentalFeaturesEnabled"]["ociEnabled"] = True
                config_path.write_text(json.dumps(config))
                repository = json.loads(root_config.read_text())
                repository["extensions"]["radius"] = "br:example.azurecr.io/radius:edge"
                root_config.write_text(json.dumps(repository))
                config["extensions"]["radius"] = repository["extensions"]["radius"]
                config_path.write_text(json.dumps(config))
                self.check_policy(root, shell, False)
                root_config.unlink()
                self.check_policy(root, shell, False)
                for name, content in pins.items():
                    self.assertEqual((sample / name).read_bytes(), content, name)
                self.assertEqual((sample / "radius-version.txt").read_text().strip(), "0.62.0")

    def test_bash_edge_and_generated_release_policy(self):
        self.check_generated_policies("bash")

    @unittest.skipUnless(shutil.which("pwsh"), "PowerShell is required for its pin-policy checks")
    def test_powershell_edge_and_generated_release_policy(self):
        self.check_generated_policies("powershell")


if __name__ == "__main__":
    unittest.main()
