from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / 'RowCompanion'
TESTS = ROOT / 'RowCompanionTests'


class SyncContractTests(unittest.TestCase):
    def test_sync_sources_exist_and_are_wired_into_project(self):
        names = sorted(p.name for p in (APP / 'Domain').glob('*.swift'))
        for expected in ('SyncModels.swift', 'SyncPolicy.swift'):
            self.assertIn(expected, names)
        test_names = sorted(p.name for p in TESTS.glob('*.swift'))
        self.assertIn('SyncPolicyTests.swift', test_names)
        project = (ROOT / 'RowCompanion.xcodeproj/project.pbxproj').read_text()
        self.assertIn('path = SyncModels.swift', project)
        self.assertIn('path = SyncPolicy.swift', project)
        self.assertIn('path = SyncPolicyTests.swift', project)

    def test_local_only_default_and_no_cloudkit_in_sync_contract(self):
        models = (APP / 'Domain' / 'SyncModels.swift').read_text()
        policy = (APP / 'Domain' / 'SyncPolicy.swift').read_text()
        self.assertIn('case localOnly', models)
        self.assertIn('public static let defaultPreference: SyncPreference = .localOnly', policy)
        for forbidden in ('import CloudKit', 'CKRecord', 'CKContainer', 'URLSession'):
            self.assertNotIn(forbidden, models + policy)

    def test_stable_operation_and_conflict_rules_are_explicit(self):
        policy = (APP / 'Domain' / 'SyncPolicy.swift').read_text()
        models = (APP / 'Domain' / 'SyncModels.swift').read_text()
        self.assertIn('deduplicatedOperations', policy)
        self.assertIn('public let id: UUID', models)
        self.assertIn('baseRevision', models)
        self.assertIn('divergent offline branches', policy)
        self.assertIn('case keepLocal', models)
        self.assertIn('case keepRemote', models)

    def test_row_history_never_sums(self):
        policy = (APP / 'Domain' / 'SyncPolicy.swift').read_text()
        self.assertIn('Neither branch is ever summed', policy)
        self.assertIn('return .conflict', policy)


if __name__ == '__main__':
    unittest.main()
