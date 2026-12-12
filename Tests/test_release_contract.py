from pathlib import Path
import importlib.util
import unittest


ROOT = Path(__file__).resolve().parents[1]


class ReleaseContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        spec = importlib.util.spec_from_file_location(
            "release_support", ROOT / "Scripts/release_support.py")
        assert spec is not None and spec.loader is not None
        cls.support = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.support)

    def test_release_workflow_uses_exact_names_and_gates(self):
        workflow = (ROOT / ".github/workflows/release.yml").read_text()
        for name in ("ASC_KEY_ID", "ASC_ISSUER_ID",
                     "ASC_KEY_P8", "ASC_TEAM_ID"):
            self.assertIn(name, workflow)
        self.assertIn("environment: testflight-release", workflow)
        self.assertIn("workflow_dispatch", workflow)
        self.assertIn("com.infinityball.rowcompanion", workflow)
        self.assertIn("Xcode_26.0.1.app", workflow)
        self.assertIn("-allowProvisioningUpdates", workflow)
        self.assertIn("xcrun altool", workflow)
        self.assertIn("wait-processing", workflow)
        self.assertIn("chmod 600", workflow)
        self.assertIn("delete-keychain", workflow)
        self.assertNotIn("continue-on-error", workflow)

    def test_project_and_store_contract(self):
        project = (ROOT / "RowCompanion.xcodeproj/project.pbxproj").read_text()
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER = com.infinityball.rowcompanion;", project)
        metadata = (ROOT / "AppStore/metadata.json").read_text()
        self.assertIn("supportUrl", metadata)
        self.assertIn("privacyPolicyUrl", metadata)
        privacy = (ROOT / "RowCompanion/PrivacyInfo.xcprivacy").read_text()
        self.assertIn("<key>NSPrivacyTracking</key>", privacy)
        self.assertIn("<false/>", privacy)

    def test_release_input_validation(self):
        class Args:
            bundle = "com.infinityball.rowcompanion"
            marketing_version = "0.1.0"
            build_number = "42"
        self.support.validate_input(Args())
        for bundle, version, build in (
            ("wrong.bundle", "0.1.0", "42"),
            ("com.infinityball.rowcompanion", "latest", "42"),
            ("com.infinityball.rowcompanion", "0.1.0", "build"),
        ):
            args = type("Args", (), {
                "bundle": bundle,
                "marketing_version": version,
                "build_number": build,
            })()
            with self.subTest(bundle=bundle, version=version, build=build):
                with self.assertRaises(SystemExit):
                    self.support.validate_input(args)


if __name__ == "__main__":
    unittest.main()
