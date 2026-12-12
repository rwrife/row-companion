from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]


class RegressionEvidenceContractTests(unittest.TestCase):
    """Host contracts for issue #6. These are not iOS/device evidence."""

    def test_end_to_end_and_dynamic_type_journeys_are_in_native_suite(self):
        ui = (ROOT / "RowCompanionUITests/RowCompanionUITests.swift").read_text()
        self.assertIn(
            "testEndToEndProgressContinuityAcrossPiecesLayoutAndRelaunch", ui
        )
        self.assertIn(
            "testAccessibilityDynamicTypeReflowsRegularWidthToStacked", ui
        )
        for required in (
            "control.completeRow",
            "control.undo",
            "control.repeatLength",
            "control.notes",
            "control.piece",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ):
            self.assertIn(required, ui)

    def test_no_application_network_or_cloud_sync_surface(self):
        source = "\n".join(
            path.read_text()
            for path in (ROOT / "RowCompanion").rglob("*.swift")
            if path.name != "CloudKitSyncTransport.swift"
        )
        for forbidden in (
            "import Network",
            "import CloudKit",
            "URLSession",
            "CKContainer",
            "NSAllowsArbitraryLoads",
        ):
            self.assertNotIn(forbidden, source)

        project = (ROOT / "RowCompanion.xcodeproj/project.pbxproj").read_text()
        self.assertNotIn("com.apple.developer.icloud", project)
        self.assertNotIn("CODE_SIGN_ENTITLEMENTS", project)

    def test_physical_device_evidence_record_is_explicit_not_inferred(self):
        verification = (ROOT / "Docs/VERIFICATION.md").read_text()
        evidence = (ROOT / "Docs/PHYSICAL_DEVICE_EVIDENCE.md").read_text()
        for required in (
            "Commit SHA:",
            "Xcode/build number:",
            "Device model:",
            "iOS and assistive-technology version:",
            "Steps:",
            "Observed outcome:",
        ):
            self.assertIn(required, evidence)
        for required in (
            "VoiceOver",
            "Lock, background/foreground",
            "third-party cloud provider",
            "Switch Control",
            "Reduce Motion",
            "Airplane mode",
        ):
            self.assertIn(required, evidence)
        self.assertIn("physical-device", verification)
        self.assertIn("Not recorded", evidence)
        self.assertIn("Outstanding", evidence)


if __name__ == "__main__":
    unittest.main()